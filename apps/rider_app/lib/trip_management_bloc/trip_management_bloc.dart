import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logger/logger.dart';
import 'package:ulendo_models/models/ride_request_result.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/active_trip.dart';

import 'trip_management_repository.dart';
import 'trip_management_event.dart';
import 'trip_management_state.dart';

/// BLoC for managing the entire rider trip lifecycle
/// Handles rider state transitions from initial → searching → accepted → in progress → completed
class TripManagementBloc
    extends Bloc<TripManagementEvent, TripManagementState> {
  final TripManagementRepository _repository;
  late final StreamSubscription<String?> _assignmentSubscription;
  StreamSubscription<ActiveTrip?>? _tripSubscription;
  final Logger _logger = Logger(
    printer: PrefixPrinter(
      PrettyPrinter(methodCount: 0),
      info: '[TripManagementBloc]',
      error: '[TripManagementBloc]',
      warning: '[TripManagementBloc]',
      debug: '[TripManagementBloc]',
    ),
  );

  TripManagementBloc({required TripManagementRepository repository})
    : _repository = repository,
      super(const TripInitial()) {
    on<RequestTripEvent>(_onRequestTrip);
    on<ActiveRideIdChangedEvent>(_onActiveRideIdChanged);
    on<TripSnapshotEvent>((event, emit) {
      if (event.rideId == state.activeRideId) {
        emit(state.copyWith(activeTrip: event.trip));
      }
    });
    on<TripWatchFailedEvent>((event, emit) {
      if (event.rideId == state.activeRideId) {
        emit(
          TripError(
            message: event.message,
            ride: state.currentRide,
            activeRideId: state.activeRideId,
            activeTrip: state.activeTrip,
          ),
        );
      }
    });
    on<AssignmentWatchFailedEvent>((event, emit) {
      emit(
        TripError(
          message: event.message,
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    });
    on<TripAcceptedEvent>(_onTripAccepted);
    on<DriverArrivingAtPickupEvent>(_onDriverArrivingAtPickup);
    on<DriverArrivedAtPickupEvent>(_onDriverArrivedAtPickup);
    on<PassengerPickedUpEvent>(_onPassengerPickedUp);
    on<DriverArrivingAtDestinationEvent>(_onDriverArrivingAtDestination);
    on<DriverArrivedAtDestinationEvent>(_onDriverArrivedAtDestination);
    on<CompleteTripEvent>(_onCompleteTrip);
    on<CancelTripEvent>(_onCancelTrip);
    on<UpdateDriverLocationEvent>(_onUpdateDriverLocation);
    on<UpdateEstimatedTimeEvent>(_onUpdateEstimatedTime);
    on<RateTripEvent>(_onRateTrip);
    _assignmentSubscription = _repository.watchActiveRideId().listen(
      (rideId) {
        if (!isClosed) add(ActiveRideIdChangedEvent(rideId));
      },
      onError: (Object error) {
        if (!isClosed) add(AssignmentWatchFailedEvent(error.toString()));
      },
    );
  }

  Future<void> _onActiveRideIdChanged(
    ActiveRideIdChangedEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (event.rideId == state.activeRideId) return;
    final current = state.currentRide;
    if ((current != null && current.rideId != event.rideId) ||
        (event.rideId == null && state.activeRideId != null)) {
      // Clear stale trip data without guessing the new trip's status.
      emit(TripInitial(activeRideId: event.rideId));
    } else {
      emit(state.copyWith(activeRideId: event.rideId, activeTrip: null));
    }
    final previous = _tripSubscription;
    _tripSubscription = null;
    await previous?.cancel();
    final rideId = event.rideId;
    if (isClosed ||
        emit.isDone ||
        rideId == null ||
        state.activeRideId != rideId) {
      return;
    }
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

  @override
  Future<void> close() async {
    await _assignmentSubscription.cancel();
    final closing = super.close();
    await _tripSubscription?.cancel();
    await closing;
  }

  /// Handle trip request
  Future<void> _onRequestTrip(
    RequestTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (state is TripRequesting ||
        state.currentRide != null ||
        state.activeRideId != null) {
      return;
    }
    emit(const TripRequesting());
    try {
      _logger.i(
        'Requesting trip from ${event.pickup.address} to ${event.dropoff.address}',
      );
      final ride = await _repository.requestTrip(
        pickup: event.pickup,
        dropoff: event.dropoff,
      );
      if (emit.isDone) return;
      if (state is! TripRequesting) return;
      if (state.activeRideId != null && state.activeRideId != ride.rideId) {
        return;
      }
      emit(
        TripSearching(
          ride: ride,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
      _logger.i('Trip requested successfully: ${ride.rideId}');
    } catch (e) {
      _logger.e('Error requesting trip', error: e);
      if (emit.isDone) return;
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle trip acceptance from driver
  Future<void> _onTripAccepted(
    TripAcceptedEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Trip accepted by driver');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        TripAccepted(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.accepted,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling trip acceptance', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle driver arriving at pickup
  Future<void> _onDriverArrivingAtPickup(
    DriverArrivingAtPickupEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Driver arriving at pickup');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        DriverEnRouteToPickup(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.accepted,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling driver arriving at pickup', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle driver arrived at pickup
  Future<void> _onDriverArrivedAtPickup(
    DriverArrivedAtPickupEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Driver has arrived at pickup location');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        WaitingForPickup(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.arrived,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling driver arrived at pickup', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle passenger picked up
  Future<void> _onPassengerPickedUp(
    PassengerPickedUpEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Passenger picked up');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        TripInProgress(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.inProgress,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling passenger picked up', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle driver arriving at destination
  Future<void> _onDriverArrivingAtDestination(
    DriverArrivingAtDestinationEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Driver arriving at destination');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        DriverArrivingAtDestination(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.inProgress,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling driver arriving at destination', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle driver arrived at destination
  Future<void> _onDriverArrivedAtDestination(
    DriverArrivedAtDestinationEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Driver has arrived at destination');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        ArrivedAtDestination(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.inProgress,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error handling driver arrived at destination', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle trip completion
  Future<void> _onCompleteTrip(
    CompleteTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Trip completed, waiting for rating');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        RatingTrip(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.completed,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error completing trip', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Handle trip cancellation
  Future<void> _onCancelTrip(
    CancelTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Trip cancelled');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        TripCancelled(
          ride: ride,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    } catch (e) {
      _logger.e('Error cancelling trip', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }

  /// Update driver location in real-time
  Future<void> _onUpdateDriverLocation(
    UpdateDriverLocationEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.d('Driver location updated');
      // State remains the same, just logging the update
    } catch (e) {
      _logger.e('Error updating driver location', error: e);
    }
  }

  /// Update estimated arrival time
  Future<void> _onUpdateEstimatedTime(
    UpdateEstimatedTimeEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.d('Estimated time updated');
      // State remains the same, just logging the update
    } catch (e) {
      _logger.e('Error updating estimated time', error: e);
    }
  }

  /// Handle trip rating submission
  Future<void> _onRateTrip(
    RateTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    try {
      _logger.i('Trip rated');
      final ride = state.currentRide;
      if (ride == null) return;
      emit(
        TripCompleted(
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
          ride: RideRequestResult(
            rideId: ride.rideId,
            status: RideStatus.completed,
          ),
        ),
      );
    } catch (e) {
      _logger.e('Error rating trip', error: e);
      emit(
        TripError(
          message: e.toString(),
          ride: state.currentRide,
          activeRideId: state.activeRideId,
          activeTrip: state.activeTrip,
        ),
      );
    }
  }
}
