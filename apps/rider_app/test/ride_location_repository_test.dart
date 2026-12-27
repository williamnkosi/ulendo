import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    show Prediction;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

Position _position(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.utc(2026, 1, 1),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  final repository = RideLocationRepository();

  for (final coordinates in <(String?, String?)>[
    (null, '28'),
    ('-15', null),
    ('invalid', '28'),
    ('NaN', '28'),
    ('-15', 'Infinity'),
    ('90.1', '28'),
    ('-90.1', '28'),
    ('-15', '180.1'),
    ('-15', '-180.1'),
  ]) {
    test('rejects invalid coordinates $coordinates', () {
      expect(
        () => repository.resolve(
          Prediction(
            description: 'Pickup',
            lat: coordinates.$1,
            lng: coordinates.$2,
          ),
        ),
        throwsFormatException,
      );
    });
  }

  test('accepts geographic boundaries', () {
    expect(
      repository.resolve(
        Prediction(description: 'Pickup', lat: '-90', lng: '180'),
      ),
      const Location(lat: -90, lng: 180, address: 'Pickup'),
    );
    expect(
      repository.resolve(
        Prediction(description: 'Pickup', lat: '90', lng: '-180'),
      ),
      const Location(lat: 90, lng: -180, address: 'Pickup'),
    );
  });

  for (final address in <String?>[null, '', '   ']) {
    test('rejects empty address $address', () {
      expect(
        () => repository.resolve(
          Prediction(description: address, lat: '-15', lng: '28'),
        ),
        throwsFormatException,
      );
    });
  }

  group('resolveCurrentLocation', () {
    test(
      'returns GPS coordinates with reverse-geocoded street address',
      () async {
        final client = MockClient((request) async {
          expect(request.url.host, 'maps.googleapis.com');
          expect(request.url.path, '/maps/api/geocode/json');
          expect(request.url.queryParameters['latlng'], '-13.9626,33.7741');
          expect(request.url.queryParameters['key'], 'test-key');
          return http.Response(
            jsonEncode({
              'status': 'OK',
              'results': [
                {'formatted_address': 'Kamuzu Procession Rd, Lilongwe, Malawi'},
              ],
            }),
            200,
          );
        });
        addTearDown(client.close);

        final gpsRepo = RideLocationRepository(
          isLocationServiceEnabled: () async => true,
          checkPermission: () async => LocationPermission.whileInUse,
          getCurrentPosition: () async => _position(-13.9626, 33.7741),
          httpClient: client,
          apiKey: 'test-key',
        );

        final result = await gpsRepo.resolveCurrentLocation();
        expect(
          result,
          const Location(
            lat: -13.9626,
            lng: 33.7741,
            address: 'Kamuzu Procession Rd, Lilongwe, Malawi',
          ),
        );
      },
    );

    test('falls back to formatted coordinates when reverse geocoding has no results', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'status': 'ZERO_RESULTS', 'results': []}),
          200,
        ),
      );
      addTearDown(client.close);

      final gpsRepo = RideLocationRepository(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.always,
        getCurrentPosition: () async => _position(-13.9626, 33.7741),
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await gpsRepo.resolveCurrentLocation();
      expect(
        result,
        const Location(
          lat: -13.9626,
          lng: 33.7741,
          address: 'Current location (-13.9626, 33.7741)',
        ),
      );
    });

    test('falls back to formatted coordinates when API key is missing or HTTP fails', () async {
      final gpsRepo = RideLocationRepository(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.whileInUse,
        getCurrentPosition: () async => _position(-15.7861, 35.0058),
        apiKey: '',
      );

      final result = await gpsRepo.resolveCurrentLocation();
      expect(
        result,
        const Location(
          lat: -15.7861,
          lng: 35.0058,
          address: 'Current location (-15.7861, 35.0058)',
        ),
      );
    });

    test(
      'throws serviceDisabled when device location services are off',
      () async {
        final gpsRepo = RideLocationRepository(
          isLocationServiceEnabled: () async => false,
          checkPermission: () async => LocationPermission.whileInUse,
          getCurrentPosition: () async => _position(-13.9626, 33.7741),
        );

        await expectLater(
          gpsRepo.resolveCurrentLocation(),
          throwsA(
            isA<RiderLocationException>().having(
              (e) => e.reason,
              'reason',
              RiderLocationFailureReason.serviceDisabled,
            ),
          ),
        );
      },
    );

    for (final permission in [
      LocationPermission.denied,
      LocationPermission.deniedForever,
      LocationPermission.unableToDetermine,
    ]) {
      test('throws permissionDenied for $permission', () async {
        final gpsRepo = RideLocationRepository(
          isLocationServiceEnabled: () async => true,
          checkPermission: () async => permission,
          getCurrentPosition: () async => _position(-13.9626, 33.7741),
        );

        await expectLater(
          gpsRepo.resolveCurrentLocation(),
          throwsA(
            isA<RiderLocationException>().having(
              (e) => e.reason,
              'reason',
              RiderLocationFailureReason.permissionDenied,
            ),
          ),
        );
      });
    }

    test('throws unavailable when GPS coordinates are out of range', () async {
      final gpsRepo = RideLocationRepository(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.whileInUse,
        getCurrentPosition: () async => _position(double.nan, 33.7741),
      );

      await expectLater(
        gpsRepo.resolveCurrentLocation(),
        throwsA(
          isA<RiderLocationException>().having(
            (e) => e.reason,
            'reason',
            RiderLocationFailureReason.unavailable,
          ),
        ),
      );
    });

    test('watchCoordinates emits only valid coordinate pairs', () async {
      final gpsRepo = RideLocationRepository(
        getPositionStream: () => Stream.fromIterable([
          _position(91, 33.7),
          _position(-13.9626, 33.7741),
          _position(double.nan, 33.7),
          _position(-13.9630, 33.7750),
        ]),
      );

      await expectLater(
        gpsRepo.watchCoordinates(),
        emitsInOrder([
          (lat: -13.9626, lng: 33.7741),
          (lat: -13.9630, lng: 33.7750),
          emitsDone,
        ]),
      );
    });
  });
}
