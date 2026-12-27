import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

import 'trip_management_repository.dart';
import 'trip_management_event.dart';
import 'trip_management_state.dart';

/// Only database snapshots advance trip phases. Commands initiate requests.
class TripManagementBloc
    extends Bloc<TripManagementEvent, TripManagementState> {
  TripManagementBloc({required TripManagementRepository repository})
    : _repository = repository,
      super(const TripInitial()) {
    on<RequestTripEvent>(_onRequestTrip);
    on<CancelTripEvent>(_onCancelTrip);
    on<RetryTripTrackingEvent>((event, emit) async {
      final current = state;
      if (current is! TripError || !current.canRetryTracking) return;
      final rideId = current.activeRideId;
      if (rideId != null) await _watchTrip(rideId, emit);
    });
    on<RetryTripOutcomeEvent>((event, emit) async {
      final current = state;
      if (current is! TripError || !current.canRetryOutcome) return;
      final rideId = current.activeRideId;
      if (rideId == null) return;
      await _loadOutcome(rideId, current.activeTrip, emit);
    });
    on<DismissTripCompletionEvent>((event, emit) {
      if (state is TripCompleted || state is TripEnded) {
        emit(const TripInitial());
      }
    });
    on<ActiveRideIdChangedEvent>(_onActiveRideIdChanged);
    on<TripSnapshotEvent>((event, emit) async {
      if (event.rideId != state.activeRideId ||
          (state is TripCompleted || state is TripEnded)) {
        return;
      }
      final trip = event.trip;
      if (trip != null && trip.rideId != event.rideId) return;
      _initialSnapshotTimer?.cancel();
      if (trip == null && event.rideId == _acknowledgedRideId) {
        await _loadOutcome(event.rideId, state.activeTrip, emit);
        return;
      }
      if (trip == null) {
        // A restored pointer can outlive its live record. Keep the ride ID
        // until its outcome is verified, but never strand the rider loading.
        emit(
          TripError(
            message:
                'Ride details are unavailable. Retry to confirm your ride.',
            canRetryOutcome: true,
            rideId: event.rideId,
            trip: state.activeTrip,
          ),
        );
        return;
      }
      emit(
        _cancelPending && trip.status.canCancel
            ? TripCancelling(trip: trip)
            : TripManagementState.fromTrip(trip),
      );
    });
    on<TripWatchFailedEvent>((event, emit) {
      if (event.onlyIfLoading && state is! TripLoading) return;
      if (event.rideId != state.activeRideId ||
          (state is TripCompleted || state is TripEnded)) {
        return;
      }
      emit(
        TripError(
          message: event.message,
          canRetryTracking: true,
          rideId: state.activeRideId,
          trip: state.activeTrip,
        ),
      );
    });
    on<AssignmentWatchFailedEvent>((event, emit) {
      if (state is TripCompleted || state is TripEnded) return;
      // The command acknowledgement can still provide the ride ID.
      if (state is TripRequesting) return;
      emit(
        TripError(
          message: event.message,
          canRetryTracking: state.activeRideId != null,
          rideId: state.activeRideId,
          trip: state.activeTrip,
        ),
      );
    });
    on<FocusRideFromNotificationEvent>(_onFocusRideFromNotification);
    _assignmentSubscription = _repository.watchActiveRideId().listen(
      (rideId) {
        if (!isClosed) add(ActiveRideIdChangedEvent(rideId));
      },
      onError: (Object error) {
        if (!isClosed) add(AssignmentWatchFailedEvent(error.toString()));
      },
    );
  }

  final TripManagementRepository _repository;
  late final StreamSubscription<String?> _assignmentSubscription;
  StreamSubscription<ActiveTrip?>? _tripSubscription;
  bool _cancelPending = false;
  Timer? _initialSnapshotTimer;
  String? _acknowledgedRideId;
  String? _outcomeLookupRideId;
  int _watchGeneration = 0;

  Future<void> _onActiveRideIdChanged(
    ActiveRideIdChangedEvent event,
    Emitter<TripManagementState> emit, {
    bool fromAcknowledgement = false,
  }) async {
    if (!fromAcknowledgement && event.rideId != null) {
      _acknowledgedRideId = null;
    }
    if (event.rideId == state.activeRideId) {
      if (event.rideId != null &&
          _tripSubscription == null &&
          state is! TripCompleted &&
          state is! TripEnded) {
        await _watchTrip(event.rideId!, emit);
      }
      return;
    }
    final rideId = event.rideId;
    final generation = ++_watchGeneration;
    final previousRideId = state.activeRideId;
    final previousTrip = state.activeTrip;
    if (rideId == null && (state is TripCompleted || state is TripEnded)) {
      return;
    }
    emit(
      rideId == null
          ? previousRideId == null
                ? const TripInitial()
                : TripLoading(rideId: previousRideId)
          : TripLoading(rideId: rideId),
    );
    final previous = _tripSubscription;
    _initialSnapshotTimer?.cancel();
    _tripSubscription = null;
    await previous?.cancel();
    if (rideId == null && previousRideId != null) {
      await _loadOutcome(previousRideId, previousTrip, emit);
      return;
    }
    if (isClosed ||
        emit.isDone ||
        generation != _watchGeneration ||
        rideId == null ||
        state.activeRideId != rideId) {
      return;
    }
    await _watchTrip(rideId, emit);
  }

  Future<void> _watchTrip(
    String rideId,
    Emitter<TripManagementState> emit,
  ) async {
    final generation = ++_watchGeneration;
    _initialSnapshotTimer?.cancel();
    final previous = _tripSubscription;
    _tripSubscription = null;
    emit(TripLoading(rideId: rideId));
    await previous?.cancel();
    if (isClosed ||
        emit.isDone ||
        state.activeRideId != rideId ||
        generation != _watchGeneration) {
      return;
    }
    _initialSnapshotTimer = Timer(const Duration(seconds: 15), () {
      if (!isClosed &&
          generation == _watchGeneration &&
          state.activeRideId == rideId &&
          state is TripLoading) {
        add(
          TripWatchFailedEvent(
            rideId,
            'Your request was received, but ride details are delayed. '
            'Check your connection and retry updating this ride.',
            onlyIfLoading: true,
          ),
        );
      }
    });
    _tripSubscription = _repository
        .watchTrip(rideId: rideId)
        .listen(
          (trip) {
            if (!isClosed) add(TripSnapshotEvent(rideId, trip));
          },
          onError: (Object error) {
            if (!isClosed) add(TripWatchFailedEvent(rideId, error.toString()));
          },
        );
  }

  Future<void> _loadOutcome(
    String previousRideId,
    ActiveTrip? previousTrip,
    Emitter<TripManagementState> emit,
  ) async {
    if (state.activeRideId != previousRideId ||
        _outcomeLookupRideId == previousRideId) {
      return;
    }
    _outcomeLookupRideId = previousRideId;
    emit(TripLoading(rideId: previousRideId));
    try {
      // A stale live phase cannot determine whether the ride ended or
      // completed while disconnected. Reconcile both backend records.
      final completed = await (() async {
        try {
          return await _repository.getTrip(rideId: previousRideId);
        } catch (_) {
          return await _repository.getCompletedTrip(rideId: previousRideId);
        }
      })().timeout(const Duration(seconds: 15));
      if (completed.status.canCancel ||
          completed.status == RideStatus.inProgress) {
        if (!emit.isDone &&
            state.activeRideId == previousRideId &&
            state is TripLoading) {
          await _watchTrip(previousRideId, emit);
        }
      }
      if (!emit.isDone &&
          state.activeRideId == previousRideId &&
          state is TripLoading &&
          state is! TripCompleted &&
          state is! TripEnded) {
        emit(TripManagementState.fromTrip(completed));
      }
    } catch (error) {
      if (!emit.isDone &&
          state.activeRideId == previousRideId &&
          state is TripLoading &&
          state is! TripCompleted &&
          state is! TripEnded) {
        emit(
          TripError(
            message:
                'Unable to confirm how your ride ended. '
                'Check your connection and retry.',
            canRetryOutcome: true,
            rideId: previousRideId,
            trip: previousTrip,
          ),
        );
      }
    } finally {
      if (_outcomeLookupRideId == previousRideId) _outcomeLookupRideId = null;
    }
  }

  Future<void> _onRequestTrip(
    RequestTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (state is TripRequesting || state.activeRideId != null) return;
    emit(const TripRequesting());
    try {
      final response = await _repository.requestTrip(
        pickup: event.pickup,
        dropoff: event.dropoff,
      );
      // Use only the ID to locate the backend record. Its snapshot owns phase.
      if (!emit.isDone && state is TripRequesting) {
        _acknowledgedRideId = response.rideId;
        await _onActiveRideIdChanged(
          ActiveRideIdChangedEvent(response.rideId),
          emit,
          fromAcknowledgement: true,
        );
      }
    } catch (error) {
      if (emit.isDone || state is! TripRequesting) return;
      emit(TripError(message: error.toString()));
    }
  }

  Future<void> _onCancelTrip(
    CancelTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    final trip = state.activeTrip;
    if (state is TripCancelling ||
        _cancelPending ||
        trip == null ||
        !trip.status.canCancel ||
        state is TripLoading) {
      return;
    }
    _cancelPending = true;
    emit(TripCancelling(trip: trip));
    try {
      await _repository.cancelTrip(rideId: trip.rideId);
      // The terminal snapshot owns the outcome, including an expiry race.
    } catch (error) {
      if (!emit.isDone &&
          state.activeRideId == trip.rideId &&
          state.activeTrip?.status.canCancel == true) {
        emit(
          TripError(
            message: 'Unable to cancel ride: $error',
            rideId: trip.rideId,
            trip: state.activeTrip,
          ),
        );
      }
    } finally {
      _cancelPending = false;
    }
  }

  static final _validNotificationRideId = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  Future<void> _onFocusRideFromNotification(
    FocusRideFromNotificationEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    final rideId = event.rideId.trim();
    if (!_validNotificationRideId.hasMatch(rideId)) return;
    if (state is TripRequesting) return;
    if (state.activeRideId == rideId) {
      final current = state;
      if (current is TripError && current.canRetryTracking) {
        await _watchTrip(rideId, emit);
      } else if (current is TripError && current.canRetryOutcome) {
        await _loadOutcome(rideId, current.activeTrip, emit);
      }
      return;
    }
    if (state is! TripInitial &&
        state is! TripCompleted &&
        state is! TripEnded) {
      return;
    }

    final previous = state;
    final generation = ++_watchGeneration;
    emit(TripLoading(rideId: rideId));
    try {
      final trip = await (() async {
        try {
          return await _repository.getTrip(rideId: rideId);
        } catch (_) {
          return await _repository.getCompletedTrip(rideId: rideId);
        }
      })().timeout(const Duration(seconds: 15));
      if (isClosed ||
          emit.isDone ||
          generation != _watchGeneration ||
          state.activeRideId != rideId ||
          state is! TripLoading) {
        return;
      }
      if (trip.status.canCancel || trip.status == RideStatus.inProgress) {
        await _watchTrip(rideId, emit);
        return;
      }
      emit(TripManagementState.fromTrip(trip));
    } catch (_) {
      if (!isClosed &&
          !emit.isDone &&
          generation == _watchGeneration &&
          state.activeRideId == rideId &&
          state is TripLoading) {
        emit(previous);
      }
    }
  }

  @override
  Future<void> close() async {
    _initialSnapshotTimer?.cancel();
    await _assignmentSubscription.cancel();
    final closing = super.close();
    await _tripSubscription?.cancel();
    await closing;
  }
}
