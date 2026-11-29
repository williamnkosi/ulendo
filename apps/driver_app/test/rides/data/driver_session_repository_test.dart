import 'dart:async';

import 'package:driver_app/rides/data/driver_session_repository.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/ride_status.dart';

class MockService extends Mock implements RideManagementService {}

ActiveTrip trip(String id, [RideStatus status = RideStatus.accepted]) =>
    ActiveTrip(
      rideId: id,
      riderId: 'rider',
      driverId: 'driver',
      status: status,
      pickup: const Location(lat: 1, lng: 2, address: 'Pickup'),
      dropoff: const Location(lat: 3, lng: 4, address: 'Dropoff'),
    );

void main() {
  late MockService service;
  late StreamController<bool> connection;
  late StreamController<DriverAssignment> driver;
  late StreamController<ActiveTrip?> first;
  late StreamController<ActiveTrip?> second;
  late StreamSubscription<DriverSession> subscription;
  late List<DriverSession> sessions;
  late List<Object> errors;

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() async {
    service = MockService();
    connection = StreamController<bool>.broadcast();
    driver = StreamController<DriverAssignment>.broadcast();
    first = StreamController<ActiveTrip?>.broadcast();
    second = StreamController<ActiveTrip?>.broadcast();
    when(() => service.watchConnection()).thenAnswer((_) => connection.stream);
    when(() => service.watchDriver()).thenAnswer((_) => driver.stream);
    when(() => service.watchTrip('first')).thenAnswer((_) => first.stream);
    when(() => service.watchTrip('second')).thenAnswer((_) => second.stream);
    sessions = [];
    errors = [];
    subscription = DriverSessionRepository(service)
        .watchSession()
        .listen(sessions.add, onError: (Object error) => errors.add(error));
    connection.add(true);
    await flush();
  });

  test('unchanged availability is re-emitted after reconnect', () async {
    driver.add((status: DriverStatus.available, rideId: null));
    await flush();
    connection.add(false);
    await flush();
    connection.add(true);
    await flush();
    driver.add((status: DriverStatus.available, rideId: null));
    await flush();
    expect(sessions, hasLength(2));
    expect(sessions.first, sessions.last);
    expect(errors, hasLength(1));
  });

  tearDown(() async {
    await subscription.cancel();
    expect(connection.hasListener, isFalse);
    expect(driver.hasListener, isFalse);
    expect(first.hasListener, isFalse);
    expect(second.hasListener, isFalse);
    await connection.close();
    await driver.close();
    await first.close();
    await second.close();
  });

  test(
    'initial accepted assignment and later progress are followed without FCM',
    () async {
      driver.add((status: DriverStatus.busy, rideId: 'first'));
      await flush();
      first.add(trip('first'));
      first.add(trip('first', RideStatus.arrived));
      await flush();
      expect(sessions.map((s) => s.trip?.status), [
        null,
        RideStatus.accepted,
        RideStatus.arrived,
      ]);
      expect(errors, isEmpty);
    },
  );

  test(
    'replacement and clearing detach old trip and ignore queued stale data',
    () async {
      driver.add((status: DriverStatus.busy, rideId: 'first'));
      await flush();
      driver.add((status: DriverStatus.offered, rideId: 'second'));
      await flush();
      expect(first.hasListener, isFalse);
      first.add(trip('first'));
      second.add(trip('second', RideStatus.offered));
      await flush();
      expect(sessions.last.trip?.rideId, 'second');
      driver.add((status: DriverStatus.available, rideId: null));
      await flush();
      expect(second.hasListener, isFalse);
      expect(sessions.last.rideId, isNull);
      expect(sessions.last.trip, isNull);
    },
  );

  test(
    'disconnect disables session and reconnect follows latest assignment',
    () async {
      driver.add((status: DriverStatus.busy, rideId: 'first'));
      await flush();
      first.add(trip('first'));
      await flush();
      connection.add(false);
      await flush();
      expect(errors, hasLength(1));
      expect(driver.hasListener, isFalse);
      expect(first.hasListener, isFalse);
      first.add(trip('first', RideStatus.arrived));
      connection.add(true);
      await flush();
      driver.add((status: DriverStatus.available, rideId: null));
      await flush();
      expect(sessions.last.availability, DriverStatus.available);
      expect(sessions.last.rideId, isNull);
    },
  );

  test(
    'missing record and stream errors are recoverable, never completion',
    () async {
      driver.add((status: DriverStatus.busy, rideId: 'first'));
      await flush();
      first.add(null);
      first.addError(StateError('Permission denied'));
      await flush();
      expect(errors, hasLength(2));
      expect(sessions.last.trip, isNull);
      first.add(trip('first'));
      await flush();
      expect(sessions.last.trip?.status, RideStatus.accepted);
    },
  );

  test(
    'invalid driver update detaches old trip until driver recovers',
    () async {
      driver.add((status: DriverStatus.busy, rideId: 'first'));
      await flush();
      driver.addError(const FormatException('Invalid assignment'));
      await flush();
      expect(first.hasListener, isFalse);
      expect(errors, hasLength(1));
      driver.add((status: DriverStatus.available, rideId: null));
      await flush();
      expect(sessions.last.rideId, isNull);
    },
  );
}
