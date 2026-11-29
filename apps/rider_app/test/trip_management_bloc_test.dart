import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

class MockTrips extends Mock implements TripManagementRepository {}

void main() {
  const pickup = Location(lat: 0, lng: 0, address: 'Pickup');
  const dropoff = Location(lat: 1, lng: 1, address: 'Dropoff');
  const request = RequestTripEvent(pickup: pickup, dropoff: dropoff);
  const response = RideRequestResult(
    rideId: 'ride-123',
    status: RideStatus.offered,
  );
  late MockTrips repository;

  setUp(() {
    repository = MockTrips();
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => const Stream.empty());
    when(() => repository.watchTrip(rideId: any(named: 'rideId')))
        .thenAnswer((_) => const Stream.empty());
  });

  test('starts without an active request', () async {
    final bloc = TripManagementBloc(repository: repository);
    expect(bloc.state, isA<TripInitial>());
    expect(bloc.state.currentRide, isNull);
    await bloc.close();
  });

  blocTest<TripManagementBloc, TripManagementState>(
    'retains the backend ride ID and typed status',
    build: () {
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) async => response);
      return TripManagementBloc(repository: repository);
    },
    act: (bloc) => bloc.add(request),
    expect: () => [
      isA<TripRequesting>(),
      isA<TripSearching>()
          .having((s) => s.ride.rideId, 'ride ID in emitted state', 'ride-123')
          .having((s) => s.ride.status, 'typed status', RideStatus.offered),
    ],
    verify: (bloc) {
      expect(bloc.state.currentRide?.rideId, 'ride-123');
      expect(bloc.state.currentRide?.status, RideStatus.offered);
    },
  );

  blocTest<TripManagementBloc, TripManagementState>(
    'request rejection reports an error without retaining a ride',
    build: () {
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenThrow(Exception('Request rejected'));
      return TripManagementBloc(repository: repository);
    },
    act: (bloc) => bloc.add(request),
    expect: () => [isA<TripRequesting>(), isA<TripError>()],
    verify: (bloc) => expect(bloc.state.currentRide, isNull),
  );

  test('repeated taps do not submit another pending request', () async {
    final entered = Completer<void>();
    final pending = Completer<RideRequestResult>();
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) {
          entered.complete();
          return pending.future;
        });
    final bloc = TripManagementBloc(repository: repository);
    bloc.add(request);
    await entered.future;
    expect(bloc.state, isA<TripRequesting>());
    expect(bloc.state.currentRide, isNull);
    bloc.add(request);
    await Future<void>.delayed(Duration.zero);
    pending.complete(response);
    await bloc.close();
    verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .called(1);
  });

  test('ride identity stays in state when the driver accepts', () async {
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) async => response);
    final bloc = TripManagementBloc(repository: repository);
    final searching = bloc.stream.firstWhere((s) => s is TripSearching);
    bloc.add(request);
    await searching;
    final accepted = bloc.stream.firstWhere((s) => s is TripAccepted);
    bloc.add(const TripAcceptedEvent());
    final state = await accepted;
    expect(state.currentRide?.rideId, 'ride-123');
    expect(state.currentRide?.status, RideStatus.accepted);
    bloc.add(request);
    await bloc.close();
    verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .called(1);
  });

  test(
    'restores the initial pointer without inventing trip details or status',
    () async {
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => Stream.value('existing-ride'));
      final bloc = TripManagementBloc(repository: repository);
      final state = await bloc.stream.firstWhere((s) => s.activeRideId != null);
      expect(state.activeRideId, 'existing-ride');
      expect(state.currentRide, isNull);
      expect(state, isA<TripInitial>());
      bloc.add(request);
      await bloc.close();
      verifyNever(
        () => repository.requestTrip(pickup: pickup, dropoff: dropoff),
      );
    },
  );

  test('follows pointer changes and clears it when removed', () async {
    final pointers = StreamController<String?>();
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => pointers.stream);
    final bloc = TripManagementBloc(repository: repository);
    for (final id in ['ride-1', 'ride-2', null]) {
      final next = bloc.stream.firstWhere((s) => s.activeRideId == id);
      pointers.add(id);
      final state = await next;
      expect(state.currentRide, isNull);
    }
    await bloc.close();
    expect(pointers.hasListener, isFalse);
    await pointers.close();
  });

  test(
    'pointer errors are visible and retain the last known assignment',
    () async {
      final pointers = StreamController<String?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      final bloc = TripManagementBloc(repository: repository);
      final restored = bloc.stream.firstWhere((s) => s.activeRideId != null);
      pointers.add('ride-1');
      await restored;
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      pointers.addError(StateError('Read denied'));
      final state = await failed;
      expect(state.activeRideId, 'ride-1');
      expect((state as TripError).message, contains('Read denied'));
      await bloc.close();
      await pointers.close();
    },
  );

  test('a late request response cannot restore a cleared assignment', () async {
    final pointers = StreamController<String?>();
    final entered = Completer<void>();
    final pending = Completer<RideRequestResult>();
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => pointers.stream);
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) {
          entered.complete();
          return pending.future;
        });
    final bloc = TripManagementBloc(repository: repository);
    bloc.add(request);
    await entered.future;
    final assigned = bloc.stream.firstWhere((s) => s.activeRideId != null);
    pointers.add('ride-123');
    await assigned;
    final cleared = bloc.stream.firstWhere((s) => s is TripInitial);
    pointers.add(null);
    await cleared;
    pending.complete(response);
    await bloc.close();
    expect(bloc.state, isA<TripInitial>());
    expect(bloc.state.activeRideId, isNull);
    await pointers.close();
  });

  test(
    'stores initial live data and subsequent GPS updates in state',
    () async {
      final pointers = StreamController<String?>();
      final trips = StreamController<ActiveTrip?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => trips.stream);
      final bloc = TripManagementBloc(repository: repository);
      const live = ActiveTrip(
        rideId: 'ride-123',
        riderId: 'rider',
        driverId: 'driver',
        status: RideStatus.accepted,
        pickup: pickup,
        dropoff: dropoff,
      );
      final received = bloc.stream.firstWhere((s) => s.activeTrip != null);
      pointers.add('ride-123');
      trips.add(live);
      final state = await received;
      expect(state.activeTrip, live);
      // Phase mapping is step 5; restoring data must not invent a UI phase.
      expect(state, isA<TripInitial>());
      final updated = bloc.stream.firstWhere(
        (s) => s.activeTrip?.driverLocation != null,
      );
      trips.add(
        live.copyWith(
          driverLocation: const DriverLocation(
            latitude: 40,
            longitude: -73,
            updatedAt: 1000,
          ),
        ),
      );
      expect((await updated).activeTrip?.driverLocation?.latitude, 40);
      await bloc.close();
      expect(trips.hasListener, isFalse);
      await pointers.close();
      await trips.close();
    },
  );

  test(
    'switching pointers cancels the old trip and ignores late events',
    () async {
      final pointers = StreamController<String?>();
      final firstTrip = StreamController<ActiveTrip?>();
      final secondTrip = StreamController<ActiveTrip?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-1'))
          .thenAnswer((_) => firstTrip.stream);
      when(() => repository.watchTrip(rideId: 'ride-2'))
          .thenAnswer((_) => secondTrip.stream);
      final bloc = TripManagementBloc(repository: repository);
      const first = ActiveTrip(
        rideId: 'ride-1',
        riderId: 'rider',
        driverId: 'driver',
        status: RideStatus.accepted,
        pickup: pickup,
        dropoff: dropoff,
      );
      final received = bloc.stream.firstWhere((s) => s.activeTrip != null);
      pointers.add('ride-1');
      firstTrip.add(first);
      await received;
      final switched = bloc.stream.firstWhere(
        (s) => s.activeTrip?.rideId == 'ride-2',
      );
      pointers.add('ride-2');
      secondTrip.add(first.copyWith(rideId: 'ride-2'));
      await switched;
      expect(firstTrip.hasListener, isFalse);
      bloc.add(const TripSnapshotEvent('ride-1', first));
      bloc.add(const TripWatchFailedEvent('ride-1', 'Stale error'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.activeTrip?.rideId, 'ride-2');
      final cleared = bloc.stream.firstWhere((s) => s.activeRideId == null);
      pointers.add(null);
      await cleared;
      await bloc.close();
      expect(secondTrip.hasListener, isFalse);
      await pointers.close();
      await firstTrip.close();
      await secondTrip.close();
    },
  );

  test(
    'trip read failures preserve the assignment and last known snapshot',
    () async {
      final pointers = StreamController<String?>();
      final trips = StreamController<ActiveTrip?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => trips.stream);
      final bloc = TripManagementBloc(repository: repository);
      final received = bloc.stream.firstWhere((s) => s.activeTrip != null);
      pointers.add('ride-123');
      trips.add(
        const ActiveTrip(
          rideId: 'ride-123',
          riderId: 'rider',
          driverId: 'driver',
          status: RideStatus.accepted,
          pickup: pickup,
          dropoff: dropoff,
        ),
      );
      await received;
      final failed = bloc.stream.firstWhere((s) => s is TripError);
      trips.addError(StateError('Read denied'));
      final state = await failed;
      expect(state.activeRideId, 'ride-123');
      expect(state.activeTrip?.status, RideStatus.accepted);
      await bloc.close();
      await pointers.close();
      await trips.close();
    },
  );
}
