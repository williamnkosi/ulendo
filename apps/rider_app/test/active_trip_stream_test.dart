import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/models/ride_status.dart';

class MockFunctions extends Mock implements FirebaseFunctions {}

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockEvent extends Mock implements DatabaseEvent {}

class MockSnapshot extends Mock implements DataSnapshot {}

DatabaseEvent event(Object? value) {
  final snapshot = MockSnapshot();
  final result = MockEvent();
  when(() => snapshot.value).thenReturn(value);
  when(() => result.snapshot).thenReturn(snapshot);
  return result;
}

Map<String, Object?> record({String status = 'accepted'}) => {
  'rideId': 'ride-123',
  'riderId': 'rider-123',
  'driverId': 'driver-123',
  'status': status,
  'pickup': {'latitude': 0, 'longitude': 0, 'address': 'Pickup'},
  'dropoff': {'latitude': 1, 'longitude': 2, 'address': 'Destination'},
};

void main() {
  late MockAuth auth;
  late MockDatabase database;
  late MockReference reference;
  late TripManagementRepositoryImpl repository;

  setUp(() {
    auth = MockAuth();
    database = MockDatabase();
    reference = MockReference();
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('rider-123');
    when(() => database.ref('active_rides/ride-123')).thenReturn(reference);
    repository = TripManagementRepositoryImpl(
      functions: MockFunctions(),
      auth: auth,
      database: database,
    );
  });

  test(
    'reconciliation reads an active phase while retaining ownership checks',
    () async {
      final snapshot = MockSnapshot();
      when(() => reference.get()).thenAnswer((_) async => snapshot);
      when(() => snapshot.value).thenReturn(record());
      expect(
        (await repository.getTrip(rideId: 'ride-123')).status,
        RideStatus.accepted,
      );
      for (final invalid in [
        {...record(), 'riderId': 'another-rider'},
        {...record(), 'rideId': 'another-ride'},
        null,
      ]) {
        when(() => snapshot.value).thenReturn(invalid);
        await expectLater(
          repository.getTrip(rideId: 'ride-123'),
          throwsFormatException,
        );
      }
    },
  );

  for (final status in ['cancelled', 'expired']) {
    test('loads the confirmed $status outcome after pointer removal', () async {
      final snapshot = MockSnapshot();
      when(() => snapshot.value).thenReturn(record(status: status));
      when(() => reference.get()).thenAnswer((_) async => snapshot);
      expect(
        (await repository.getEndedTrip(rideId: 'ride-123')).status.wireValue,
        status,
      );
    });
  }

  test('rejects an unconfirmed or unrelated terminal record', () async {
    final snapshot = MockSnapshot();
    when(() => reference.get()).thenAnswer((_) async => snapshot);
    for (final value in [
      record(),
      {...record(status: 'cancelled'), 'riderId': 'other'},
    ]) {
      when(() => snapshot.value).thenReturn(value);
      await expectLater(
        repository.getEndedTrip(rideId: 'ride-123'),
        throwsFormatException,
      );
    }
  });

  test(
    'decodes the initial ride and later status and location updates',
    () async {
      when(() => reference.onValue).thenAnswer(
        (_) => Stream.fromIterable([
          event(record()),
          event(record(status: 'arrived')),
          event({
            ...record(status: 'arrived'),
            'driverLocation': {
              'latitude': 40,
              'longitude': -73,
              'updatedAt': 1000,
            },
          }),
        ]),
      );
      final trips = await repository.watchTrip(rideId: 'ride-123').toList();
      expect(trips.map((t) => t!.status), [
        RideStatus.accepted,
        RideStatus.arrived,
        RideStatus.arrived,
      ]);
      expect(trips.last!.driverLocation?.latitude, 40);
      expect(trips.last!.driverLocation?.updatedAt, 1000);
    },
  );

  test('identical snapshots are not emitted twice', () async {
    when(() => reference.onValue).thenAnswer(
      (_) => Stream.fromIterable([event(record()), event(record())]),
    );
    expect(
      await repository.watchTrip(rideId: 'ride-123').toList(),
      hasLength(1),
    );
  });

  test('missing records are null, never fabricated completed trips', () async {
    when(() => reference.onValue).thenAnswer((_) => Stream.value(event(null)));
    expect(await repository.watchTrip(rideId: 'ride-123').first, isNull);
  });

  for (final value in [
    {...record(), 'riderId': 'someone-else'},
    {...record(), 'rideId': 'other-ride'},
    {...record(), 'status': 'driver_accepted'},
    {'rideId': 'ride-123'},
  ]) {
    test('rejects an unrelated or malformed live record $value', () async {
      when(() => reference.onValue)
          .thenAnswer((_) => Stream.value(event(value)));
      await expectLater(
        repository.watchTrip(rideId: 'ride-123').first,
        throwsFormatException,
      );
    });
  }

  test('unsigned users cannot subscribe', () async {
    when(() => auth.currentUser).thenReturn(null);
    await expectLater(
      repository.watchTrip(rideId: 'ride-123').first,
      throwsA(isA<StateError>()),
    );
    verifyNever(() => database.ref(any()));
  });

  test('invalid paths never reach Firebase', () async {
    await expectLater(
      repository.watchTrip(rideId: '../other').first,
      throwsFormatException,
    );
    verifyNever(() => database.ref(any()));
  });

  test('database permission errors reach the subscriber', () async {
    when(() => reference.onValue)
        .thenAnswer((_) => Stream.error(StateError('Read denied')));
    await expectLater(
      repository.watchTrip(rideId: 'ride-123').first,
      throwsA(isA<StateError>()),
    );
  });

  test('cancelling the trip consumer cancels the database listener', () async {
    final events = StreamController<DatabaseEvent>();
    final subscribed = Completer<void>();
    events.onListen = subscribed.complete;
    when(() => reference.onValue).thenAnswer((_) => events.stream);
    final subscription = repository
        .watchTrip(rideId: 'ride-123')
        .listen((_) {});
    await subscribed.future;
    await subscription.cancel();
    expect(events.hasListener, isFalse);
    await events.close();
  });
}
