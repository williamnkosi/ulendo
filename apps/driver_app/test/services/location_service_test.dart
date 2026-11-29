import 'package:driver_app/services/location_service.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mocktail/mocktail.dart';

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockPosition extends Mock implements Position {}

class MockSnapshot extends Mock implements DataSnapshot {}

void main() {
  late MockReference reference;
  late MockReference locationReference;
  late MockReference rideReference;
  late MockSnapshot pointer;
  late LocationService service;
  late LocationPermission permission;
  late bool gpsEnabled;

  setUp(() {
    permission = LocationPermission.whileInUse;
    gpsEnabled = true;
    final database = MockDatabase();
    reference = MockReference();
    locationReference = MockReference();
    rideReference = MockReference();
    final pointerReference = MockReference();
    pointer = MockSnapshot();
    final position = MockPosition();
    when(() => database.ref('drivers/driver-123')).thenReturn(reference);
    when(() => reference.child('activeRideId')).thenReturn(pointerReference);
    when(() => pointerReference.get()).thenAnswer((_) async => pointer);
    when(() => pointer.value).thenReturn(null);
    when(() => reference.child('location')).thenReturn(locationReference);
    when(() => database.ref('active_rides/ride-123/driverLocation'))
        .thenReturn(rideReference);
    when(() => locationReference.update(any())).thenAnswer((_) async {});
    when(() => rideReference.update(any())).thenAnswer((_) async {});
    when(() => locationReference.path)
        .thenReturn('drivers/driver-123/location');
    when(() => rideReference.path)
        .thenReturn('active_rides/ride-123/driverLocation');
    when(() => position.latitude).thenReturn(0);
    when(() => position.longitude).thenReturn(1);
    service = LocationService(
      database: database,
      driverId: 'driver-123',
      getPosition: () async => position,
      getPermission: () async => permission,
      serviceEnabled: () async => gpsEnabled,
    );
  });

  tearDown(() async => service.dispose());

  test(
    'publishes nested location without touching availability or tokens',
    () async {
      await service.startLocationStreaming();
      expect(service.currentLocation?.latitude, 0);
      expect(service.currentLocation?.longitude, 1);
      final updates =
          verify(() => locationReference.update(captureAny())).captured.single
              as Map;
      expect(updates, {
        'latitude': 0.0,
        'longitude': 1.0,
        'updatedAt': ServerValue.timestamp,
      });
      await service.stopLocationStreaming();
      expect(service.isStreaming(), isFalse);
      verifyNever(() => reference.remove());
    },
  );

  test('failed initial upload prevents streaming from starting', () async {
    when(() => locationReference.update(any()))
        .thenAnswer((_) async => throw StateError('Write denied'));
    final failure = service.listenToLocationUpdates().first;
    final observed = expectLater(
      failure,
      throwsA(isA<LocationServiceException>()),
    );
    await expectLater(
      service.startLocationStreaming(),
      throwsA(isA<LocationServiceException>()),
    );
    await observed;
    expect(service.isStreaming(), isFalse);
    expect(service.currentLocation, isNull);
    verifyNever(() => reference.remove());
  });

  test('periodic permission loss is visible and tracking recovers after restoration', () async {
    final failures = <Object>[];
    final locations = <Object>[];
    final subscription = service.listenToLocationUpdates().listen(
      locations.add,
      onError: failures.add,
    );
    await service.startLocationStreaming(
      updateInterval: const Duration(milliseconds: 10),
    );
    permission = LocationPermission.denied;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(
      failures.whereType<LocationServiceException>().any(
        (e) => e.message.contains('permission'),
      ),
      isTrue,
    );
    permission = LocationPermission.whileInUse;
    final count = locations.length;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(locations.length, greaterThan(count));
    await subscription.cancel();
  });

  test('disabled GPS reports an actionable error without uploading', () async {
    gpsEnabled = false;
    final failure = expectLater(
      service.listenToLocationUpdates().first,
      throwsA(
        isA<LocationServiceException>().having(
          (e) => e.message,
          'message',
          contains('GPS is off'),
        ),
      ),
    );
    await expectLater(
      service.startLocationStreaming(),
      throwsA(isA<LocationServiceException>()),
    );
    await failure;
    verifyNever(() => locationReference.update(any()));
  });

  test(
    'assigned drivers publish to the ride and still emit local GPS updates',
    () async {
      when(() => pointer.value).thenReturn('ride-123');
      final local = service.listenToLocationUpdates().first;
      await service.startLocationStreaming();
      expect((await local).longitude, 1);
      verify(
        () => rideReference.update({
          'latitude': 0.0,
          'longitude': 1.0,
          'updatedAt': ServerValue.timestamp,
        }),
      ).called(1);
      verifyNever(() => locationReference.update(any()));
      verifyNever(() => reference.update(any()));
    },
  );

  test(
    'publication follows assignment changes and returns after completion',
    () async {
      await service.startLocationStreaming();
      await service.stopLocationStreaming();
      when(() => pointer.value).thenReturn('ride-123');
      await service.startLocationStreaming();
      await service.stopLocationStreaming();
      when(() => pointer.value).thenReturn(null);
      await service.startLocationStreaming();
      verify(() => locationReference.update(any())).called(2);
      verify(() => rideReference.update(any())).called(1);
    },
  );
}
