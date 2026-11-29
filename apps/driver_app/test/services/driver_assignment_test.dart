import 'dart:async';

import 'package:driver_app/services/ride_management_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/ride_status.dart';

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

Map<String, Object?> record({
  String status = 'accepted',
  String driver = 'driver-123',
  String id = 'ride-1',
}) => {
  'rideId': id,
  'riderId': 'rider-1',
  'driverId': driver,
  'status': status,
  'pickup': {'latitude': 1, 'longitude': 2, 'address': 'Pickup'},
  'dropoff': {'latitude': 3, 'longitude': 4, 'address': 'Dropoff'},
};

void main() {
  late RideManagementService service;
  late MockAuth auth;
  late StreamController<DatabaseEvent> driver;
  late StreamController<DatabaseEvent> ride;

  setUp(() {
    final db = MockDatabase();
    auth = MockAuth();
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('driver-123');
    driver = StreamController<DatabaseEvent>();
    ride = StreamController<DatabaseEvent>();
    final driverRef = MockReference();
    final rideRef = MockReference();
    when(() => db.ref('drivers/driver-123')).thenReturn(driverRef);
    when(() => db.ref('active_rides/ride-1')).thenReturn(rideRef);
    when(() => driverRef.onValue).thenAnswer((_) => driver.stream);
    when(() => rideRef.onValue).thenAnswer((_) => ride.stream);
    service = RideManagementService(database: db, auth: auth);
  });

  tearDown(() async {
    // Some tests only consume one of these single-subscription streams.
    // Closing an unlistened stream has no completion until it is listened to.
    unawaited(driver.close());
    unawaited(ride.close());
  });

  test('restores availability and assignment together', () async {
    final result = service.watchDriver().first;
    driver.add(event({'status': 'busy', 'activeRideId': 'ride-1'}));
    expect(await result, (status: DriverStatus.busy, rideId: 'ride-1'));
  });

  test('new driver record defaults to offline', () async {
    final result = service.watchDriver().first;
    driver.add(event(null));
    expect(await result, (status: DriverStatus.offline, rideId: null));
  });

  test('location-only updates do not repeat assignment', () async {
    final results = <DriverAssignment>[];
    final sub = service.watchDriver().listen(results.add);
    driver.add(event({'status': 'available'}));
    driver.add(
      event({
        'status': 'available',
        'location': {'latitude': 1},
      }),
    );
    await Future<void>.delayed(Duration.zero);
    expect(results, hasLength(1));
    await sub.cancel();
  });

  for (final invalid in [
    {'status': 'unknown'},
    {'status': 'busy'},
    {'status': 'offered'},
    {'status': 'available', 'activeRideId': '../ride'},
    {'status': 'available', 'activeRideId': 3},
  ]) {
    test('rejects inconsistent driver record $invalid', () async {
      final assertion = expectLater(
        service.watchDriver().first,
        throwsFormatException,
      );
      driver.add(event(invalid));
      await assertion;
    });
  }

  for (final status in [
    'offered',
    'accepted',
    'arrived',
    'in_progress',
    'completed',
  ]) {
    test('decodes existing $status trip for recovery', () async {
      final result = service.watchTrip('ride-1').first;
      ride.add(event(record(status: status)));
      expect((await result)?.status, RideStatus.fromWire(status));
    });
  }

  for (final invalid in [
    record(driver: 'other-driver'),
    record(id: 'other-ride'),
    record(status: 'requested'),
    record(status: 'unknown'),
    {
      ...record(),
      'pickup': {'latitude': 999, 'longitude': 2, 'address': 'Pickup'},
    },
  ]) {
    test(
      'rejects foreign or malformed trip ${invalid['status']}/${invalid['driverId']}/${invalid['rideId']}',
      () async {
        final assertion = expectLater(
          service.watchTrip('ride-1').first,
          throwsFormatException,
        );
        ride.add(event(invalid));
        await assertion;
      },
    );
  }

  test('missing live trip is explicit and not completion', () async {
    final result = service.watchTrip('ride-1').first;
    ride.add(event(null));
    expect(await result, isNull);
  });

  test('unsigned callers cannot follow assignments', () async {
    when(() => auth.currentUser).thenReturn(null);
    await expectLater(
      service.watchDriver().first,
      throwsA(isA<RideManagementException>()),
    );
  });
}
