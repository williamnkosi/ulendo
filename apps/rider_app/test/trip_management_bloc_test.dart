import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

class MockTrips extends Mock implements TripManagementRepository {}

void main() {
  const pickup = Location(lat: 0, lng: 0, address: 'Pickup');
  const dropoff = Location(lat: 1, lng: 1, address: 'Destination');
  const request = RequestTripEvent(pickup: pickup, dropoff: dropoff);
  const response = RideRequestResult(
    rideId: 'ride-123',
    status: RideStatus.offered,
  );
  late MockTrips repository;
  late StreamController<String?> pointers;
  late StreamController<ActiveTrip?> trips;
  late bool tripsWereListened;
  late TripManagementBloc bloc;

  ActiveTrip trip(RideStatus status, {String id = 'ride-123'}) => ActiveTrip(
    rideId: id,
    riderId: 'rider',
    driverId: 'driver',
    status: status,
    pickup: pickup,
    dropoff: dropoff,
  );
  Future<void> snapshot(ActiveTrip value) async {
    final next = bloc.stream.firstWhere((s) => s.activeTrip == value);
    trips.add(value);
    await next;
  }

  Future<void> assign() async {
    final next = bloc.stream.firstWhere((s) => s is TripLoading);
    pointers.add('ride-123');
    await next;
  }

  setUp(() {
    repository = MockTrips();
    pointers = StreamController<String?>();
    tripsWereListened = false;
    trips = StreamController<ActiveTrip?>(
      onListen: () => tripsWereListened = true,
    );
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => pointers.stream);
    when(() => repository.watchTrip(rideId: 'ride-123'))
        .thenAnswer((_) => trips.stream);
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) async => response);
    when(() => repository.getCompletedTrip(rideId: 'ride-123'))
        .thenAnswer((_) async => trip(RideStatus.completed));
    when(() => repository.getTrip(rideId: 'ride-123'))
        .thenAnswer((_) => repository.getEndedTrip(rideId: 'ride-123'));
    bloc = TripManagementBloc(repository: repository);
  });
  tearDown(() async {
    if (!bloc.isClosed) await bloc.close();
    await pointers.close();
    if (!tripsWereListened) trips.stream.listen((_) {});
    await trips.close();
  });

  for (final outcome in [
    RideStatus.cancelled,
    RideStatus.expired,
    RideStatus.declined,
  ]) {
    test('$outcome is recovered when the pointer clears first', () async {
      await assign();
      await snapshot(trip(RideStatus.offered));
      when(() => repository.getEndedTrip(rideId: 'ride-123'))
          .thenAnswer((_) async => trip(outcome));
      final ended = bloc.stream.firstWhere((s) => s is TripEnded);
      pointers.add(null);
      await ended;
      expect(bloc.state.activeTrip?.status, outcome);
      final dismissed = bloc.stream.firstWhere((s) => s is TripInitial);
      bloc.add(const DismissTripCompletionEvent());
      await dismissed;
    });
  }

  test(
    'cancellation blocks repeated taps and retains the trip on failure',
    () async {
      await assign();
      await snapshot(trip(RideStatus.accepted));
      final pending = Completer<void>();
      when(() => repository.cancelTrip(rideId: 'ride-123'))
          .thenAnswer((_) => pending.future);
      final cancelling = bloc.stream.firstWhere((s) => s is TripCancelling);
      bloc.add(const CancelTripEvent());
      await cancelling;
      bloc.add(const CancelTripEvent());
      await Future<void>.delayed(Duration.zero);
      verify(() => repository.cancelTrip(rideId: 'ride-123')).called(1);
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      pending.completeError(StateError('Network unavailable'));
      await failed;
      expect(bloc.state.activeTrip?.status, RideStatus.accepted);
      when(() => repository.cancelTrip(rideId: 'ride-123'))
          .thenAnswer((_) async {});
      final retried = bloc.stream.firstWhere((s) => s is TripCancelling);
      bloc.add(const CancelTripEvent());
      await retried;
      await snapshot(trip(RideStatus.cancelled));
      expect(bloc.state, isA<TripEnded>());
    },
  );

  test('a late cancellation error cannot overwrite a started ride', () async {
    await assign();
    await snapshot(trip(RideStatus.arrived));
    final pending = Completer<void>();
    when(() => repository.cancelTrip(rideId: 'ride-123'))
        .thenAnswer((_) => pending.future);
    final cancelling = bloc.stream.firstWhere((s) => s is TripCancelling);
    bloc.add(const CancelTripEvent());
    await cancelling;
    await snapshot(trip(RideStatus.inProgress));
    pending.completeError(StateError('Already started'));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state, isA<TripInProgress>());
  });

  test('initial state has no assignment or trip', () {
    expect(bloc.state, isA<TripInitial>());
    expect(bloc.state.activeRideId, isNull);
    expect(bloc.state.activeTrip, isNull);
  });

  test(
    'request acknowledgement tracks its ride without waiting for the pointer',
    () async {
      final pending = bloc.stream.firstWhere((s) => s is TripRequesting);
      bloc.add(request);
      await pending;
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripLoading>());
      expect(bloc.state.activeRideId, 'ride-123');
      expect(bloc.state.activeTrip, isNull);
      pointers.add('ride-123');
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.activeTrip, isNull);
      await snapshot(trip(RideStatus.offered));
      expect(bloc.state, isA<TripOffered>());
      verify(() => repository.watchTrip(rideId: 'ride-123')).called(1);
      verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .called(1);
    },
  );

  test(
    'restoring a pointer loads its snapshot before selecting a phase',
    () async {
      await assign();
      expect(bloc.state.activeRideId, 'ride-123');
      expect(bloc.state.activeTrip, isNull);
      bloc.add(request);
      await snapshot(trip(RideStatus.inProgress));
      expect(bloc.state, isA<TripInProgress>());
      verifyNever(
        () => repository.requestTrip(pickup: pickup, dropoff: dropoff),
      );
    },
  );

  test(
    'backend snapshots drive all six phases while preserving trip identity',
    () async {
      await assign();
      final phases = <RideStatus, Matcher>{
        RideStatus.requested: isA<TripSearching>(),
        RideStatus.offered: isA<TripOffered>(),
        RideStatus.accepted: isA<TripAccepted>(),
        RideStatus.arrived: isA<WaitingForPickup>(),
        RideStatus.inProgress: isA<TripInProgress>(),
        RideStatus.completed: isA<TripCompleted>(),
      };
      for (final entry in phases.entries) {
        final value = trip(entry.key);
        await snapshot(value);
        expect(bloc.state, entry.value);
        expect(bloc.state.activeRideId, 'ride-123');
        expect(bloc.state.activeTrip, value);
      }
    },
  );

  test(
    'GPS updates refresh data without changing the accepted phase',
    () async {
      await assign();
      await snapshot(trip(RideStatus.accepted));
      final updated = trip(RideStatus.accepted).copyWith(
        driverLocation: const DriverLocation(
          latitude: 40,
          longitude: -73,
          updatedAt: 1000,
        ),
      );
      await snapshot(updated);
      expect(bloc.state, isA<TripAccepted>());
      expect(bloc.state.activeTrip?.driverLocation?.latitude, 40);
    },
  );

  test(
    'a late request acknowledgement cannot overwrite a newer accepted snapshot',
    () async {
      final entered = Completer<void>();
      final pending = Completer<RideRequestResult>();
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) {
            entered.complete();
            return pending.future;
          });
      bloc.add(request);
      await entered.future;
      await assign();
      await snapshot(trip(RideStatus.accepted));
      pending.complete(response);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripAccepted>());
    },
  );

  test('request errors are visible when no trip has been created', () async {
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenThrow(Exception('Request rejected'));
    final failed = bloc.stream.firstWhere((s) => s is TripError);
    bloc.add(request);
    await failed;
    expect(bloc.state.activeTrip, isNull);
    expect((bloc.state as TripError).message, contains('Request rejected'));
  });

  test(
    'stream errors retain trip data and a later snapshot restores the phase',
    () async {
      await assign();
      await snapshot(trip(RideStatus.accepted));
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      trips.addError(StateError('Read denied'));
      await failed;
      expect(bloc.state.activeRideId, 'ride-123');
      expect(bloc.state.activeTrip?.status, RideStatus.accepted);
      await snapshot(trip(RideStatus.arrived));
      expect(bloc.state, isA<WaitingForPickup>());
    },
  );

  test('missing live data does not imply completion', () async {
    await assign();
    await snapshot(trip(RideStatus.inProgress));
    final missing = bloc.stream.firstWhere((s) => s is TripError);
    trips.add(null);
    await missing;
    expect(bloc.state.activeTrip?.status, RideStatus.inProgress);
    expect((bloc.state as TripError).canRetryOutcome, isTrue);
    expect(bloc.state.activeRideId, 'ride-123');
    final cleared = bloc.stream.firstWhere((s) => s is TripCompleted);
    pointers.add(null);
    await cleared;
    expect(bloc.state.activeTrip?.status, RideStatus.completed);
    final dismissed = bloc.stream.firstWhere((s) => s is TripInitial);
    bloc.add(const DismissTripCompletionEvent());
    await dismissed;
    expect(bloc.state.activeRideId, isNull);
  });

  test(
    'restored missing ride exposes retry and recovers saved completion',
    () async {
      await assign();
      final missing = bloc.stream.firstWhere((s) => s is TripError);
      trips.add(null);
      await missing;
      expect(bloc.state.activeRideId, 'ride-123');
      expect((bloc.state as TripError).canRetryOutcome, isTrue);
      final completed = bloc.stream.firstWhere((s) => s is TripCompleted);
      bloc.add(const RetryTripOutcomeEvent());
      await completed;
      final dismissed = bloc.stream.firstWhere((s) => s is TripInitial);
      bloc.add(const DismissTripCompletionEvent());
      await dismissed;
      expect(bloc.state.activeRideId, isNull);
    },
  );

  test('missing ride retry remains available after failure and recovers a live trip', () async {
    await assign();
    final missing = bloc.stream.firstWhere((s) => s is TripError);
    trips.add(null);
    await missing;
    when(() => repository.getCompletedTrip(rideId: 'ride-123'))
        .thenThrow(StateError('Offline'));
    final failed = bloc.stream.firstWhere(
      (s) => s is TripError && s.message.contains('Unable to confirm'),
    );
    bloc.add(const RetryTripOutcomeEvent());
    await failed;
    expect((bloc.state as TripError).canRetryOutcome, isTrue);
    expect(bloc.state.activeRideId, 'ride-123');
    bloc.add(request);
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => repository.requestTrip(pickup: pickup, dropoff: dropoff));
    final restored = trip(RideStatus.accepted);
    when(() => repository.getTrip(rideId: 'ride-123'))
        .thenAnswer((_) async => restored);
    when(() => repository.watchTrip(rideId: 'ride-123'))
        .thenAnswer((_) => Stream.value(restored));
    final accepted = bloc.stream.firstWhere((s) => s is TripAccepted);
    bloc.add(const RetryTripOutcomeEvent());
    await accepted;
    expect(bloc.state.activeTrip, restored);
  });

  test(
    'pointer removal confirms completion without a final live snapshot',
    () async {
      await assign();
      await snapshot(trip(RideStatus.inProgress));
      final completed = bloc.stream.firstWhere((s) => s is TripCompleted);
      pointers.add(null);
      await completed;
      verify(() => repository.getCompletedTrip(rideId: 'ride-123')).called(1);
      expect(trips.hasListener, isFalse);
    },
  );

  test('a failed history read does not fabricate completion', () async {
    when(() => repository.getCompletedTrip(rideId: 'ride-123'))
        .thenThrow(StateError('History unavailable'));
    await assign();
    await snapshot(trip(RideStatus.inProgress));
    final failed = bloc.stream.firstWhere((s) => s is TripError);
    pointers.add(null);
    await failed;
    expect(bloc.state.activeTrip?.status, RideStatus.inProgress);
    expect(bloc.state, isNot(isA<TripCompleted>()));
  });

  test('a delayed history result cannot overwrite a new assignment', () async {
    final history = Completer<ActiveTrip>();
    final entered = Completer<void>();
    when(() => repository.getCompletedTrip(rideId: 'ride-123')).thenAnswer((_) {
      entered.complete();
      return history.future;
    });
    await assign();
    pointers.add(null);
    await entered.future;
    final nextTrips = StreamController<ActiveTrip?>();
    when(() => repository.watchTrip(rideId: 'ride-2'))
        .thenAnswer((_) => nextTrips.stream);
    final next = bloc.stream.firstWhere(
      (s) => s.activeTrip?.rideId == 'ride-2',
    );
    pointers.add('ride-2');
    nextTrips.add(trip(RideStatus.offered, id: 'ride-2'));
    await next;
    history.complete(trip(RideStatus.completed));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state, isA<TripOffered>());
    expect(bloc.state.activeRideId, 'ride-2');
    await bloc.close();
    await nextTrips.close();
  });

  test(
    'outcome retry confirms completion before allowing another request',
    () async {
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenThrow(StateError('Offline'));
      await assign();
      await snapshot(trip(RideStatus.inProgress));
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      pointers.add(null);
      await failed;
      expect((bloc.state as TripError).canRetryOutcome, isTrue);
      bloc.add(request);
      await Future<void>.delayed(Duration.zero);
      verifyNever(
        () => repository.requestTrip(pickup: pickup, dropoff: dropoff),
      );
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenAnswer((_) async => trip(RideStatus.completed));
      final completed = bloc.stream.firstWhere((s) => s is TripCompleted);
      bloc.add(const RetryTripOutcomeEvent());
      await completed;
      final dismissed = bloc.stream.firstWhere((s) => s is TripInitial);
      bloc.add(const DismissTripCompletionEvent());
      await dismissed;
      final requesting = bloc.stream.firstWhere((s) => s is TripRequesting);
      bloc.add(request);
      await requesting;
      verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .called(1);
    },
  );

  test(
    'repeated retry taps run one lookup and failures remain retryable',
    () async {
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenThrow(StateError('Offline'));
      await assign();
      await snapshot(trip(RideStatus.inProgress));
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      pointers.add(null);
      await failed;
      clearInteractions(repository);
      final history = Completer<ActiveTrip>();
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenAnswer((_) => history.future);
      bloc.add(const RetryTripOutcomeEvent());
      bloc.add(const RetryTripOutcomeEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripLoading>());
      verify(() => repository.getCompletedTrip(rideId: 'ride-123')).called(1);
      final retried = bloc.stream.firstWhere((s) => s is TripError);
      history.completeError(StateError('Still offline'));
      await retried;
      expect((bloc.state as TripError).canRetryOutcome, isTrue);
      expect(bloc.state.activeTrip?.status, RideStatus.inProgress);
    },
  );

  test('a stale pre-pickup snapshot can reconcile a completed ride', () async {
    await assign();
    await snapshot(trip(RideStatus.accepted));
    final completed = bloc.stream.firstWhere((s) => s is TripCompleted);
    pointers.add(null);
    await completed;
    expect(bloc.state.activeTrip?.status, RideStatus.completed);
  });

  test(
    'switching assignments cancels the old listener and ignores stale phases',
    () async {
      await assign();
      final old = trip(RideStatus.accepted);
      await snapshot(old);
      final nextTrips = StreamController<ActiveTrip?>();
      when(() => repository.watchTrip(rideId: 'ride-2'))
          .thenAnswer((_) => nextTrips.stream);
      final changed = bloc.stream.firstWhere(
        (s) => s.activeTrip?.rideId == 'ride-2',
      );
      pointers.add('ride-2');
      nextTrips.add(trip(RideStatus.offered, id: 'ride-2'));
      await changed;
      expect(trips.hasListener, isFalse);
      bloc.add(
        TripSnapshotEvent(
          'ride-123',
          old.copyWith(status: RideStatus.completed),
        ),
      );
      bloc.add(const TripWatchFailedEvent('ride-123', 'Stale failure'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripOffered>());
      expect(bloc.state.activeRideId, 'ride-2');
      await bloc.close();
      expect(nextTrips.hasListener, isFalse);
      expect(pointers.hasListener, isFalse);
      await nextTrips.close();
    },
  );

  test(
    'a delayed empty pointer reconciles the acknowledged active ride',
    () async {
      final loading = bloc.stream.firstWhere((s) => s is TripLoading);
      bloc.add(request);
      await loading;
      await Future<void>.delayed(Duration.zero);
      final nextTrips = StreamController<ActiveTrip?>();
      when(() => repository.getTrip(rideId: 'ride-123'))
          .thenAnswer((_) async => trip(RideStatus.accepted));
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => nextTrips.stream);
      final accepted = bloc.stream.firstWhere((s) => s is TripAccepted);
      pointers.add(null);
      await accepted;
      final arrived = bloc.stream.firstWhere((s) => s is WaitingForPickup);
      nextTrips.add(trip(RideStatus.arrived));
      await arrived;
      verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .called(1);
      await bloc.close();
      await nextTrips.close();
    },
  );

  test(
    'simultaneous acknowledgement and assignment start one ride listener',
    () async {
      final pending = Completer<RideRequestResult>();
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) => pending.future);
      final requesting = bloc.stream.firstWhere((s) => s is TripRequesting);
      bloc.add(request);
      await requesting;
      pending.complete(response);
      pointers.add('ride-123');
      await Future<void>.delayed(Duration.zero);
      await snapshot(trip(RideStatus.offered));
      verify(() => repository.watchTrip(rideId: 'ride-123')).called(1);
    },
  );

  test('duplicate taps submit one pending request', () async {
    final entered = Completer<void>();
    final pending = Completer<RideRequestResult>();
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) {
          entered.complete();
          return pending.future;
        });
    bloc.add(request);
    await entered.future;
    bloc.add(request);
    await Future<void>.delayed(Duration.zero);
    pending.complete(response);
    await Future<void>.delayed(Duration.zero);
    verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .called(1);
  });

  test(
    'acknowledged ride can recover completion without a pointer event',
    () async {
      final loading = bloc.stream.firstWhere((s) => s is TripLoading);
      bloc.add(request);
      await loading;
      final completed = bloc.stream.firstWhere((s) => s is TripCompleted);
      trips.add(null);
      await completed;
      expect(bloc.state.activeRideId, 'ride-123');
      verify(() => repository.getCompletedTrip(rideId: 'ride-123')).called(1);
      verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .called(1);
    },
  );

  test(
    'pointer failure while requesting still permits acknowledgement fallback',
    () async {
      final pending = Completer<RideRequestResult>();
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) => pending.future);
      final requesting = bloc.stream.firstWhere((s) => s is TripRequesting);
      bloc.add(request);
      await requesting;
      pointers.addError(StateError('Assignment stream unavailable'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripRequesting>());
      final loading = bloc.stream.firstWhere((s) => s is TripLoading);
      pending.complete(response);
      await loading;
      await snapshot(trip(RideStatus.accepted));
      expect(bloc.state, isA<TripAccepted>());
      bloc.add(
        const TripWatchFailedEvent(
          'ride-123',
          'Outdated timeout',
          onlyIfLoading: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<TripAccepted>());
    },
  );

  test(
    'a late acknowledgement cannot replace a different backend assignment',
    () async {
      final pending = Completer<RideRequestResult>();
      final nextTrips = StreamController<ActiveTrip?>();
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) => pending.future);
      when(() => repository.watchTrip(rideId: 'ride-2'))
          .thenAnswer((_) => nextTrips.stream);
      final requesting = bloc.stream.firstWhere((s) => s is TripRequesting);
      bloc.add(request);
      await requesting;
      final next = bloc.stream.firstWhere((s) => s is TripAccepted);
      pointers.add('ride-2');
      nextTrips.add(trip(RideStatus.accepted, id: 'ride-2'));
      await next;
      pending.complete(response);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.activeRideId, 'ride-2');
      verifyNever(() => repository.watchTrip(rideId: 'ride-123'));
      await bloc.close();
      await nextTrips.close();
    },
  );
}
