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
    on<DismissTripCompletionEvent>((event, emit) {
      if (state is TripCompleted) emit(const TripInitial());
    });
    on<ActiveRideIdChangedEvent>(_onActiveRideIdChanged);
    on<TripSnapshotEvent>((event, emit) {
      if (event.rideId != state.activeRideId || state is TripCompleted) return;
      final trip = event.trip;
      if (trip != null && trip.rideId != event.rideId) return;
      emit(
        trip == null
            ? TripLoading(rideId: event.rideId)
            : TripManagementState.fromTrip(trip),
      );
    });
    on<TripWatchFailedEvent>((event, emit) {
      if (event.rideId != state.activeRideId || state is TripCompleted) return;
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
    final previousRideId = state.activeRideId;
    final previousTrip = state.activeTrip;
    if (rideId == null && state is TripCompleted) return;
    emit(
      rideId == null
          ? previousRideId == null
                ? const TripInitial()
                : TripLoading(rideId: previousRideId)
          : TripLoading(rideId: rideId),
    );
    final previous = _tripSubscription;
    _tripSubscription = null;
    await previous?.cancel();
    if (rideId == null && previousRideId != null) {
      try {
        final completed = await _repository.getCompletedTrip(
          rideId: previousRideId,
        );
        if (!emit.isDone &&
            state.activeRideId == previousRideId &&
            state is! TripCompleted) {
          emit(TripCompleted(trip: completed));
        }
      } catch (error) {
        if (!emit.isDone &&
            state.activeRideId == previousRideId &&
            state is! TripCompleted) {
          emit(
            TripError(
              message: 'Unable to load completed ride: $error',
              rideId: previousRideId,
              trip: previousTrip,
            ),
          );
        }
      }
      return;
    }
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
