import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/location_data.dart';
import 'package:ulendo_models/models/ride_request.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/ride_command.dart';

import '../../services/location_service.dart';
import '../../services/driver_presence_service.dart';
import '../../services/polyline_service.dart';
import '../../services/ride_management_service.dart';
import '../data/driver_session_repository.dart';
part 'ride_management_event.dart';
part 'ride_management_state.dart';
part 'ride_management_bloc.freezed.dart';

/// Backend snapshots own lifecycle state. Late commands cannot resurrect rides.
class RideManagementBloc
    extends Bloc<RideManagementEvent, RideManagementState> {
  RideManagementBloc({
    required LocationService locationService,
    required PolylineService polylineService,
    required RideManagementService rideManagementService,
    DriverSessionRepository? sessionRepository,
    DriverPresenceService? presenceService,
    this.canGoOnline,
  }) : _location = locationService,
       _polylines = polylineService,
       _commands = rideManagementService,
       _presence = presenceService ?? DriverPresenceService(),
       _repository =
           sessionRepository ?? DriverSessionRepository(rideManagementService),
       super(const Synchronizing()) {
    on<_SessionChanged>(_onSession);
    on<_SyncFailed>((event, emit) {
      if (event.revision == _revision) {
        _synchronized = false;
        _availabilityTarget = null;
        _clearAction();
        if (_session?.trip != null) {
          _action = const TripActionFeedback.reconnecting();
          _render(emit);
        } else {
          emit(SyncFailure(event.message));
        }
      }
    });
    on<RetrySyncEvent>((event, emit) async {
      if (_session?.trip == null) emit(const Synchronizing());
      await _listen();
    });
    on<RetryTrackingEvent>((event, emit) async {
      if (!isOnline || _retryingTracking) return;
      _retryingTracking = true;
      try {
        try {
          await _tracking;
        } catch (_) {
          // Retry from the restored settings even if the previous start failed.
        }
        if (!isOnline || isClosed) return;
        await _location.stopLocationStreaming();
        await _startTracking();
      } catch (error) {
        _showTrackingIssue(error);
      } finally {
        _retryingTracking = false;
      }
    });
    on<DismissActionFeedbackEvent>((event, emit) {
      if (_action is TripActionFailure && _synchronized) {
        _clearAction();
        _render(emit);
      }
    });
    on<DismissEndedEvent>((event, emit) {
      if (_synchronized && _session?.rideId == null) {
        _ended = null;
        _render(emit);
      }
    });
    on<UpdateLocationEvent>((event, emit) {
      _currentLocation = event.currentLocation;
      if (_synchronized) _render(emit);
    });
    on<GoOnlineEvent>((event, emit) => _availability(true, emit));
    on<GoOfflineEvent>((event, emit) => _availability(false, emit));
    on<DeclineRideEvent>(
      (event, emit) => _command(
        RideCommand.decline,
        RideStatus.offered,
        _commands.declineRide,
        emit,
      ),
    );
    on<AcceptRideEvent>(
      (event, emit) => _command(
        RideCommand.accept,
        RideStatus.offered,
        _commands.acceptRide,
        emit,
      ),
    );
    on<ArrivedAtPickupEvent>(
      (event, emit) => _command(
        RideCommand.arriveAtPickup,
        RideStatus.accepted,
        _commands.arriveAtPickup,
        emit,
      ),
    );
    on<PassengerPickedUpEvent>(
      (event, emit) => _command(
        RideCommand.start,
        RideStatus.arrived,
        _commands.startRide,
        emit,
      ),
    );
    on<CompleteRideEvent>(
      (event, emit) => _command(
        RideCommand.complete,
        RideStatus.inProgress,
        _commands.completeRide,
        emit,
      ),
    );
    // Track the authenticated connection even while availability is offline.
    // Going online also awaits start(), so a failed initial registration can
    // never make a driver available without retrying presence publication.
    unawaited(_presence.start().catchError((Object error) {}));
    unawaited(_listen());
  }

  /// Tracking health does not replace the confirmed ride phase.
  final trackingWarning = ValueNotifier<String?>(null);
  final Future<bool> Function()? canGoOnline;
  void _showTrackingIssue(Object error) {
    if (isClosed) return;
    trackingWarning.value = error is LocationServiceException
        ? error.message
        : 'Location tracking is interrupted. Check GPS and your connection.';
  }

  final LocationService _location;
  final PolylineService _polylines;
  final RideManagementService _commands;
  final DriverPresenceService _presence;
  final DriverSessionRepository _repository;
  StreamSubscription<DriverSession>? _sessionSubscription;
  StreamSubscription<LocationData>? _locationSubscription;
  DriverSession? _session;
  ActiveTrip? _lastTrip;
  ActiveTrip? _completed;
  RideStatus? _ended;
  LocationData? _currentLocation;
  Set<Polyline> _route = {};
  (String, RideStatus)? _routeKey;
  Future<void>? _tracking;
  bool _retryingTracking = false;
  int _revision = 0;
  int _listenerVersion = 0;
  bool _synchronized = false;
  bool _commandPending = false;
  bool? _availabilityTarget;
  TripActionFeedback _action = const TripActionFeedback.idle();
  (String, RideStatus)? _actionOrigin;
  Object? _tripCommandToken;

  void _clearAction() {
    // A confirmed phase change resolves the logical action even if its HTTP
    // acknowledgement is late. Its completion must not unlock a newer action.
    if (_tripCommandToken != null) {
      _tripCommandToken = null;
      _commandPending = false;
    }
    _action = const TripActionFeedback.idle();
    _actionOrigin = null;
  }

  bool get isOnline =>
      _session != null && _session!.availability != DriverStatus.offline;
  bool get canChangeAvailability =>
      _synchronized && _session?.rideId == null && _availabilityTarget == null;

  Future<void> _listen() async {
    final version = ++_listenerVersion;
    _revision++;
    _synchronized = false;
    _availabilityTarget = null;
    _clearAction();
    await _sessionSubscription?.cancel();
    if (isClosed || version != _listenerVersion) return;
    _sessionSubscription = _repository.watchSession().listen(
      (session) {
        if (!isClosed && version == _listenerVersion) {
          _synchronized = false;
          add(_SessionChanged(session, ++_revision));
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!isClosed && version == _listenerVersion) {
          _synchronized = false;
          add(
            _SyncFailed(
              'Unable to synchronize your trip. Check your connection and retry.',
              ++_revision,
            ),
          );
        }
      },
    );
  }

  Future<void> _startTracking() async {
    if (_tracking != null) return _tracking;
    final task = _startTrackingOnce();
    _tracking = task;
    try {
      await task;
    } finally {
      _tracking = null;
    }
  }

  Future<void> _startTrackingOnce() async {
    _locationSubscription ??= _location.listenToLocationUpdates().listen((
      location,
    ) {
      if (!isClosed) {
        trackingWarning.value = null;
        add(UpdateLocationEvent(location));
      }
    }, onError: (Object error, StackTrace stack) => _showTrackingIssue(error));
    await _presence.start();
    if (!_location.isStreaming()) {
      await _location.startLocationStreaming(
        updateInterval: const Duration(seconds: 10),
      );
    }
    _currentLocation = _location.currentLocation ?? _currentLocation;
    trackingWarning.value = null;
  }

  Future<void> _onSession(
    _SessionChanged event,
    Emitter<RideManagementState> emit,
  ) async {
    if (event.revision != _revision) return;
    final previous = _lastTrip;
    if (_action is TripActionReconnecting) _clearAction();
    if (_actionOrigin case final origin?) {
      if (event.session.rideId != origin.$1 ||
          (event.session.trip != null &&
              event.session.trip!.status != origin.$2)) {
        _clearAction();
      }
    }
    if (event.session.rideId != null &&
        event.session.rideId != previous?.rideId) {
      _lastTrip = null;
      _completed = null;
      _ended = null;
    }
    _session = event.session;
    if (event.session.rideId != null ||
        (_availabilityTarget == true &&
            event.session.availability == DriverStatus.available) ||
        (_availabilityTarget == false &&
            event.session.availability == DriverStatus.offline)) {
      _availabilityTarget = null;
    }
    final trip = event.session.trip;
    if (trip != null) {
      _lastTrip = trip;
      _completed = null;
      if (_routeKey != (trip.rideId, trip.status)) _route = {};
    }
    if (event.session.rideId != null && trip == null) {
      _route = {};
      _routeKey = null;
      if (previous?.rideId == event.session.rideId) {
        _session = (
          availability: event.session.availability,
          rideId: event.session.rideId,
          trip: previous,
        );
        _action = const TripActionFeedback.reconnecting();
        _render(emit);
      } else {
        emit(const Synchronizing());
      }
      return;
    }
    if (event.session.rideId == null) {
      if (previous != null) _synchronized = false;
      if (event.session.availability == DriverStatus.offline) _completed = null;
      _route = {};
      _routeKey = null;
      // Only server history proves completion, never a missing live record.
      if (previous != null &&
          (previous.status == RideStatus.inProgress ||
              previous.status == RideStatus.completed)) {
        emit(const Synchronizing());
        try {
          final completed = await _repository.getCompletedTrip(previous.rideId);
          if (event.revision != _revision || emit.isDone) return;
          _completed = completed;
          _lastTrip = null;
        } catch (_) {
          if (event.revision == _revision && !emit.isDone) {
            emit(
              const SyncFailure(
                'Trip ended, but its summary could not be loaded. Retry to synchronize.',
              ),
            );
          }
          return;
        }
      } else {
        // A cleared offer assignment is sufficient to release this driver.
        // Matching may already have removed their access to the ride while
        // continuing the rider's search. Do not require its terminal record.
        if (previous != null && previous.status != RideStatus.offered) {
          emit(const Synchronizing());
          try {
            final ended =
                previous.status == RideStatus.cancelled ||
                    previous.status == RideStatus.expired ||
                    previous.status == RideStatus.declined
                ? previous
                : await _repository.getEndedTrip(previous.rideId);
            if (event.revision != _revision || emit.isDone) return;
            _ended = ended?.status;
          } catch (_) {
            if (event.revision == _revision && !emit.isDone) {
              emit(
                const SyncFailure(
                  'Unable to load the ride outcome. Retry synchronization.',
                ),
              );
            }
            return;
          }
        }
        _lastTrip = null;
      }
    }
    _synchronized = true;
    _render(emit);
    if (event.session.availability == DriverStatus.offline) {
      trackingWarning.value = null;
      try {
        await _tracking;
        if (event.revision != _revision || emit.isDone) return;
        await _locationSubscription?.cancel();
        _locationSubscription = null;
        await _location.stopLocationStreaming();
      } catch (_) {
        // The backend has already confirmed offline availability.
      }
      return;
    }
    try {
      await _startTracking();
    } catch (error) {
      _showTrackingIssue(error);
    }
    if (event.revision != _revision || emit.isDone) return;
    _render(emit);
    if (trip == null ||
        (trip.status != RideStatus.accepted &&
            trip.status != RideStatus.inProgress) ||
        _currentLocation == null) {
      return;
    }
    final key = (trip.rideId, trip.status);
    if (_routeKey == key) return;
    _routeKey = key;
    final destination = trip.status == RideStatus.accepted
        ? trip.pickup
        : trip.dropoff;
    Set<Polyline> route;
    try {
      route = await _polylines.getPolylines(
        pickupLat: _currentLocation!.latitude,
        pickupLng: _currentLocation!.longitude,
        dropoffLat: destination.lat,
        dropoffLng: destination.lng,
      );
    } catch (_) {
      route = {};
    }
    if (event.revision != _revision || emit.isDone) return;
    _route = route;
    _render(emit);
  }

  void _render(Emitter<RideManagementState> emit) {
    final session = _session;
    if (session == null) return;
    final trip = session.trip;
    if (session.rideId != null && trip == null) {
      emit(const Synchronizing());
      return;
    }
    if (trip == null) {
      if (_availabilityTarget case final target?) {
        emit(
          AvailabilityChanging(
            goingOnline: target,
            currentLocation: _currentLocation,
          ),
        );
        return;
      }
      if (_ended case final status?) {
        emit(RideEnded(status));
        return;
      }
      if (_completed case final completed?) {
        emit(
          RideCompleted(
            rideRequest: _request(completed),
            rideId: completed.rideId,
            currentLocation: _currentLocation,
          ),
        );
      } else {
        emit(
          session.availability == DriverStatus.offline
              ? const Offline()
              : Online(currentLocation: _currentLocation),
        );
      }
      return;
    }
    final request = _request(trip);
    switch (trip.status) {
      case RideStatus.offered:
        emit(
          RideOffered(
            notification: RideNotificationMessage(
              rideId: trip.rideId,
              driverId: trip.driverId,
              status: trip.status.wireValue,
              pickupLat: trip.pickup.lat,
              pickupLng: trip.pickup.lng,
              pickupAddress: trip.pickup.address,
              dropoffLat: trip.dropoff.lat,
              dropoffLng: trip.dropoff.lng,
              dropoffAddress: trip.dropoff.address,
            ),
            currentLocation: _currentLocation,
            action: _action,
          ),
        );
      case RideStatus.accepted:
        emit(
          EnRouteToPickup(
            rideRequest: request,
            rideId: trip.rideId,
            currentLocation: _currentLocation,
            polylines: _route,
            action: _action,
          ),
        );
      case RideStatus.arrived:
        emit(
          Waiting(
            rideRequest: request,
            rideId: trip.rideId,
            currentLocation: _currentLocation,
            action: _action,
          ),
        );
      case RideStatus.inProgress:
        emit(
          EnRouteToDestination(
            rideRequest: request,
            rideId: trip.rideId,
            currentLocation: _currentLocation,
            polylines: _route,
            action: _action,
          ),
        );
      case RideStatus.completed:
        emit(
          RideCompleted(
            rideRequest: request,
            rideId: trip.rideId,
            currentLocation: _currentLocation,
          ),
        );
      case RideStatus.cancelled:
      case RideStatus.expired:
      case RideStatus.declined:
        emit(RideEnded(trip.status));
      case RideStatus.requested:
        emit(const SyncFailure('Unexpected assignment. Retry to synchronize.'));
    }
  }

  RideRequest _request(ActiveTrip trip) =>
      RideRequest(pickup: trip.pickup, dropoff: trip.dropoff);

  Future<void> _availability(
    bool online,
    Emitter<RideManagementState> emit,
  ) async {
    if (!canChangeAvailability || _commandPending) return;
    _commandPending = true;
    _availabilityTarget = online;
    emit(
      AvailabilityChanging(
        goingOnline: online,
        currentLocation: _currentLocation,
      ),
    );
    final revision = _revision;
    try {
      if (online) {
        if (canGoOnline != null && !await canGoOnline!()) {
          throw StateError('Permissions and notifications are not ready.');
        }
        _completed = null;
        await _startTracking();
        if (revision != _revision || isClosed) return;
        if (_currentLocation == null) {
          throw StateError('No GPS location available');
        }
        await _commands.goOnline();
      } else {
        await _commands.goOffline();
      }
      if (revision == _revision && !emit.isDone) {
        // Completion can already leave the driver available. An idempotent
        // command may produce no new snapshot, so reuse the confirmed session.
        final target = online ? DriverStatus.available : DriverStatus.offline;
        if (_synchronized &&
            _session?.rideId == null &&
            _session?.availability == target) {
          _availabilityTarget = null;
        }
        _render(emit);
      }
      // The stream, rather than the acknowledgement, updates lifecycle state.
    } catch (error) {
      if (error is LocationServiceException) _showTrackingIssue(error);
      if (revision == _revision && !emit.isDone) {
        _availabilityTarget = null;
        emit(
          const RideManagementError(
            'Unable to change availability. Please retry.',
          ),
        );
        if (online && !isOnline) await _location.stopLocationStreaming();
      }
    } finally {
      _commandPending = false;
    }
  }

  Future<void> _command(
    RideCommand action,
    RideStatus expected,
    Future<void> Function(String) command,
    Emitter<RideManagementState> emit,
  ) async {
    final trip = _session?.trip;
    if (!_synchronized ||
        _commandPending ||
        _action is TripActionSubmitting ||
        _action is TripActionAwaitingConfirmation ||
        trip == null ||
        trip.status != expected) {
      return;
    }
    _commandPending = true;
    final origin = (trip.rideId, expected);
    final token = Object();
    _tripCommandToken = token;
    _actionOrigin = origin;
    _action = TripActionFeedback.submitting(action);
    _render(emit);
    try {
      await command(trip.rideId);
      if (identical(_tripCommandToken, token) &&
          _actionOrigin == origin &&
          !emit.isDone) {
        _action = TripActionFeedback.awaitingConfirmation(action);
        if (_synchronized) _render(emit);
      }
    } catch (_) {
      if (identical(_tripCommandToken, token) &&
          _actionOrigin == origin &&
          !emit.isDone) {
        _action = TripActionFeedback.failure(
          action,
          'Could not confirm the trip update. Your last confirmed trip is shown.',
        );
        if (_synchronized) _render(emit);
      }
    } finally {
      if (identical(_tripCommandToken, token)) {
        _tripCommandToken = null;
        _commandPending = false;
      }
    }
  }

  @override
  Future<void> close() async {
    _listenerVersion++;
    _revision++;
    await _sessionSubscription?.cancel();
    await _presence.dispose();
    try {
      await _tracking;
    } catch (_) {}
    await _locationSubscription?.cancel();
    await _location.dispose();
    await super.close();
    trackingWarning.dispose();
  }
}
