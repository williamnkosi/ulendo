import 'package:test/test.dart';
import 'package:ulendo_models/ulendo_models.dart';

void main() {
  Map<String, dynamic> validWire({String status = 'completed'}) => {
    'rideId': 'ride-1',
    'riderId': 'rider-1',
    'driverId': 'driver-1',
    'status': status,
    'pickup': {
      'latitude': -13.9626,
      'longitude': 33.7741,
      'address': 'Area 3, Lilongwe',
    },
    'dropoff': {
      'latitude': -13.9833,
      'longitude': 33.7833,
      'address': 'City Centre, Lilongwe',
    },
    'completedAt': 1764772200000,
    'createdAt': 1764771000000,
    'acceptedAt': 1764771100000,
    'arrivedAt': 1764771300000,
    'startedAt': 1764771400000,
    'driverDetails': {
      'driverId': 'driver-1',
      'name': 'Thoko Banda',
      'vehicleMake': 'Toyota',
      'vehicleModel': 'Corolla',
      'vehicleColor': 'Silver',
      'plate': 'LL 2048',
    },
  };

  test('fromWire parses valid completed ride history item', () {
    final item = RideHistoryItem.fromWire(validWire());

    expect(item.rideId, 'ride-1');
    expect(item.riderId, 'rider-1');
    expect(item.driverId, 'driver-1');
    expect(item.status, RideStatus.completed);
    expect(item.pickup.address, 'Area 3, Lilongwe');
    expect(item.dropoff.address, 'City Centre, Lilongwe');
    expect(item.completedAt, 1764772200000);
    expect(item.driverDetails?.name, 'Thoko Banda');
    expect(
      item.completedDateTime,
      DateTime.fromMillisecondsSinceEpoch(1764772200000, isUtc: true).toLocal(),
    );
  });

  test('fromWire rejects non-completed status and invalid fields', () {
    expect(
      () => RideHistoryItem.fromWire(validWire(status: 'in_progress')),
      throwsFormatException,
    );
    expect(
      () => RideHistoryItem.fromWire({...validWire(), 'completedAt': -1}),
      throwsFormatException,
    );
    expect(
      () => RideHistoryItem.fromWire({...validWire(), 'rideId': ''}),
      throwsFormatException,
    );
    expect(() => RideHistoryItem.fromWire('not a map'), throwsFormatException);
  });

  test('fromWire ignores mismatched driverDetails without failing', () {
    final wire = validWire();
    (wire['driverDetails'] as Map<String, dynamic>)['driverId'] = 'other';

    final item = RideHistoryItem.fromWire(wire);
    expect(item.driverDetails, isNull);
  });
}
