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
    on<CancelTripEvent>(_onCancelTrip);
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
    on<TripSnapshotEvent>((event, emit) {
      if (event.rideId != state.activeRideId ||
          (state is TripCompleted || state is TripEnded)) {
        return;
      }
      final trip = event.trip;
      if (trip != null && trip.rideId != event.rideId) return;
      emit(
        trip == null
            ? TripLoading(rideId: event.rideId)
            : _cancelPending && trip.status.canCancel
            ? TripCancelling(trip: trip)
            : TripManagementState.fromTrip(trip),
      );
    });
    on<TripWatchFailedEvent>((event, emit) {
      if (event.rideId != state.activeRideId ||
          (state is TripCompleted || state is TripEnded)) {
        return;
      }
      emit(
        TripError(
          message: event.message,
          rideId: state.activeRideId,
          trip: state.activeTrip,
        ),
      );
    });
    on<AssignmentWatchFailedEvent>((event, emit) {
      if (state is TripCompleted || state is TripEnded) return;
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
  bool _cancelPending = false;

  Future<void> _onActiveRideIdChanged(
    ActiveRideIdChangedEvent event,
    Emitter<TripManagementState> emit,
  ) async {
    if (event.rideId == state.activeRideId) return;
    final rideId = event.rideId;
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
    _tripSubscription = null;
    await previous?.cancel();
    if (rideId == null && previousRideId != null) {
      await _loadOutcome(previousRideId, previousTrip, emit);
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

  Future<void> _loadOutcome(
    String previousRideId,
    ActiveTrip? previousTrip,
    Emitter<TripManagementState> emit,
  ) async {
    if (state.activeRideId != previousRideId) return;
    emit(TripLoading(rideId: previousRideId));
    try {
      // A stale live phase cannot determine whether the ride ended or
      // completed while disconnected. Reconcile both backend records.
      final completed = await (() async {
        try {
          return await _repository.getEndedTrip(rideId: previousRideId);
        } catch (_) {
          return await _repository.getCompletedTrip(rideId: previousRideId);
        }
      })().timeout(const Duration(seconds: 15));
      if (!emit.isDone &&
          state.activeRideId == previousRideId &&
          state is! TripCompleted &&
          state is! TripEnded) {
        emit(TripManagementState.fromTrip(completed));
      }
    } catch (error) {
      if (!emit.isDone &&
          state.activeRideId == previousRideId &&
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
    }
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

  @override
  Future<void> close() async {
    await _assignmentSubscription.cancel();
    final closing = super.close();
    await _tripSubscription?.cancel();
    await closing;
  }
}
