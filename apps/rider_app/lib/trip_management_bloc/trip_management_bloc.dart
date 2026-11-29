import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_models/models/active_trip.dart';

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
    on<ActiveRideIdChangedEvent>(_onActiveRideIdChanged);
    on<TripSnapshotEvent>((event, emit) {
      if (event.rideId != state.activeRideId) return;
      final trip = event.trip;
      if (trip != null && trip.rideId != event.rideId) return;
      emit(
        trip == null
            ? TripLoading(rideId: event.rideId)
            : TripManagementState.fromTrip(trip),
      );
    });
    on<TripWatchFailedEvent>((event, emit) {
      if (event.rideId != state.activeRideId) return;
      emit(
        TripError(
          message: event.message,
          rideId: state.activeRideId,
          trip: state.activeTrip,
        ),
      );
    });
    on<AssignmentWatchFailedEvent>((event, emit) {
      emit(
        TripError(
          message: event.message,
          rideId: state.activeRideId,
          trip: state.activeTrip,
        ),
      );
    });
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

  Future<void> _onActiveRideIdChanged(
    ActiveRideIdChangedEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (event.rideId == state.activeRideId) return;
    final rideId = event.rideId;
    emit(rideId == null ? const TripInitial() : TripLoading(rideId: rideId));
    final previous = _tripSubscription;
    _tripSubscription = null;
    await previous?.cancel();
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

  Future<void> _onRequestTrip(
    RequestTripEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (state is TripRequesting || state.activeRideId != null) return;
    emit(const TripRequesting());
    try {
      await _repository.requestTrip(
        pickup: event.pickup,
        dropoff: event.dropoff,
      );
      // The acknowledgement must not overwrite a newer backend snapshot.
    } catch (error) {
      if (emit.isDone || state is! TripRequesting) return;
      emit(TripError(message: error.toString()));
    }
  }

  @override
  Future<void> close() async {
    await _assignmentSubscription.cancel();
    final closing = super.close();
    await _tripSubscription?.cancel();
    await closing;
  }
}
