import 'package:driver_app/services/location_service.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mocktail/mocktail.dart';

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockPosition extends Mock implements Position {}

void main() {
  late MockReference reference;
  late LocationService service;

  setUp(() {
    final database = MockDatabase();
    reference = MockReference();
    final position = MockPosition();
    when(() => database.ref('drivers/driver-123')).thenReturn(reference);
    when(() => reference.update(any())).thenAnswer((_) async {});
    when(() => position.latitude).thenReturn(0);
    when(() => position.longitude).thenReturn(1);
    service = LocationService(
      database: database,
      driverId: 'driver-123',
      getPosition: () async => position,
      getPermission: () async => LocationPermission.whileInUse,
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
          verify(() => reference.update(captureAny())).captured.single as Map;
      expect(updates, {
        'location/latitude': 0.0,
        'location/longitude': 1.0,
        'location/updatedAt': ServerValue.timestamp,
      });
      await service.stopLocationStreaming();
      expect(service.isStreaming(), isFalse);
      verifyNever(() => reference.remove());
    },
  );

  test('failed initial upload prevents streaming from starting', () async {
    when(() => reference.update(any()))
        .thenAnswer((_) async => throw StateError('Write denied'));
    await expectLater(
      service.startLocationStreaming(),
      throwsA(isA<LocationServiceException>()),
    );
    expect(service.isStreaming(), isFalse);
    expect(service.currentLocation, isNull);
    verifyNever(() => reference.remove());
  });
}
