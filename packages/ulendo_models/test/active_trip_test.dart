import 'package:test/test.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

Map<String, Object?> snapshot({String status = 'accepted'}) => {
  'rideId': 'ride-123',
  'riderId': 'rider-123',
  'driverId': 'driver-123',
  'status': status,
  'pickup': {'latitude': 0, 'longitude': 0, 'address': 'Pickup'},
  'dropoff': {'latitude': 1, 'longitude': 2.5, 'address': 'Destination'},
};

void main() {
  test(
    'driver location freshness matches backend age and clock-skew boundaries',
    () {
      final now = DateTime.fromMillisecondsSinceEpoch(1000000);
      for (final entry in {
        -5001: false,
        -5000: true,
        0: true,
        45000: true,
        45001: false,
      }.entries) {
        final sample = DriverLocation(
          latitude: 0,
          longitude: 0,
          updatedAt: now.millisecondsSinceEpoch - entry.key,
        );
        expect(
          sample.isRecentAt(now),
          entry.value,
          reason: 'age ${entry.key}ms',
        );
      }
      expect(
        const DriverLocation(
          latitude: 0,
          longitude: 0,
          updatedAt: -1,
        ).isRecentAt(now),
        isFalse,
      );
    },
  );

  final details = {
    'driverId': 'driver-123',
    'name': 'Jane Banda',
    'vehicleMake': 'Toyota',
    'vehicleModel': 'Corolla',
    'vehicleColor': 'Silver',
    'plate': 'ABC 123',
  };

  test('decodes identification only for the assigned driver', () {
    final trip = ActiveTrip.fromWire({...snapshot(), 'driverDetails': details});
    expect(trip.driverDetails?.name, 'Jane Banda');
    expect(trip.driverDetails?.plate, 'ABC 123');
    expect(
      trip.copyWith(status: RideStatus.arrived).driverDetails,
      trip.driverDetails,
    );
  });

  for (final invalid in [
    {...details, 'driverId': 'another-driver'},
    {...details, 'plate': ''},
    {...details, 'vehicleModel': null},
    {...details, 'name': 42},
    'invalid',
  ]) {
    test(
      'invalid optional identification preserves trip tracking: $invalid',
      () {
        final trip = ActiveTrip.fromWire({
          ...snapshot(),
          'driverDetails': invalid,
        });
        expect(trip.driverDetails, isNull);
        expect(trip.status, RideStatus.accepted);
      },
    );
  }

  test('decodes the complete backend trip without changing location JSON', () {
    final trip = ActiveTrip.fromWire(snapshot());
    expect(trip.rideId, 'ride-123');
    expect(trip.riderId, 'rider-123');
    expect(trip.driverId, 'driver-123');
    expect(trip.status, RideStatus.accepted);
    expect(trip.pickup.lat, 0);
    expect(trip.pickup.lng, 0);
    expect(trip.dropoff.lng, 2.5);
    expect(trip.dropoff.address, 'Destination');
    expect(trip.driverLocation, isNull);
  });

  test('requested trips can exist before a driver is assigned', () {
    final trip = ActiveTrip.fromWire(
      snapshot(status: 'requested')..remove('driverId'),
    );
    expect(trip.status, RideStatus.requested);
    expect(trip.driverId, isNull);
    expect(trip.driverLocation, isNull);
  });

  test('a request cancelled before assignment has no driver', () {
    final trip = ActiveTrip.fromWire(
      snapshot(status: 'cancelled')..remove('driverId'),
    );
    expect(trip.status, RideStatus.cancelled);
    expect(trip.driverId, isNull);
  });

  for (final status in RideStatus.values) {
    test('decodes ${status.wireValue} into a typed status', () {
      expect(
        ActiveTrip.fromWire(snapshot(status: status.wireValue)).status,
        status,
      );
    });
  }

  test('decodes optional live position including server timestamp', () {
    final trip = ActiveTrip.fromWire({
      ...snapshot(),
      'driverLocation': {
        'latitude': 40.5,
        'longitude': -73,
        'updatedAt': 1795918420924,
      },
    });
    expect(trip.driverLocation?.latitude, 40.5);
    expect(trip.driverLocation?.longitude, -73.0);
    expect(trip.driverLocation?.updatedAt, 1795918420924);
  });

  test('snapshots have value equality and immutable copy updates', () {
    final first = ActiveTrip.fromWire(snapshot());
    expect(first, ActiveTrip.fromWire(snapshot()));
    final arrived = first.copyWith(status: RideStatus.arrived);
    expect(arrived.rideId, first.rideId);
    expect(arrived.pickup, first.pickup);
    expect(arrived.status, RideStatus.arrived);
    expect(first.status, RideStatus.accepted);
  });

  for (final value in [
    null,
    'invalid',
    [],
    {},
    {...snapshot(), 'rideId': ''},
    {...snapshot(), 'riderId': null},
    {...snapshot(), 'status': 'driver_accepted'},
    {...snapshot(), 'driverId': null},
    {...snapshot(), 'driverId': 123},
    {
      ...snapshot(),
      'pickup': {'lat': 0, 'lng': 0, 'address': 'Legacy'},
    },
    {
      ...snapshot(),
      'pickup': {'latitude': 91, 'longitude': 0, 'address': 'Bad'},
    },
    {
      ...snapshot(),
      'dropoff': {'latitude': 0, 'longitude': -181, 'address': 'Bad'},
    },
    {
      ...snapshot(),
      'dropoff': {'latitude': double.nan, 'longitude': 0, 'address': 'Bad'},
    },
    {
      ...snapshot(),
      'pickup': {'latitude': 0, 'longitude': 0, 'address': ''},
    },
    {
      ...snapshot(),
      'driverLocation': {'latitude': 0, 'longitude': 0},
    },
    {
      ...snapshot(),
      'driverLocation': {'latitude': 0, 'longitude': 0, 'updatedAt': 'now'},
    },
    {
      ...snapshot(),
      'driverLocation': {
        'latitude': 0,
        'longitude': double.infinity,
        'updatedAt': 1,
      },
    },
    {
      ...snapshot(status: 'requested'),
      'driverId': null,
      'driverLocation': {'latitude': 0, 'longitude': 0, 'updatedAt': 1},
    },
  ]) {
    test('rejects malformed trip data $value', () {
      expect(() => ActiveTrip.fromWire(value), throwsFormatException);
    });
  }
}
