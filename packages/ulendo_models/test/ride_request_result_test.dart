import 'package:test/test.dart';
import 'package:ulendo_models/models/ride_request_result.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/rider_command.dart';

void main() {
  test('rider request targets the deployed request callable', () {
    expect(RiderCommand.requestRide.functionName, 'requestRideFunction');
  });

  for (final status in [RideStatus.requested, RideStatus.offered]) {
    test('parses ${status.name} without old success or location fields', () {
      final result = RideRequestResult.fromWire({
        'rideId': 'ride-123',
        'status': status.wireValue,
      });
      expect(result.rideId, 'ride-123');
      expect(result.status, status);
    });
  }

  for (final input in [
    null,
    [],
    'invalid',
    {},
    {'rideId': '', 'status': 'requested'},
    {'rideId': '../bad', 'status': 'requested'},
    {'rideId': 123, 'status': 'requested'},
    {'rideId': 'ride-123'},
    {'rideId': 'ride-123', 'status': 'accepted'},
    {'rideId': 'ride-123', 'status': 'unknown'},
  ]) {
    test('rejects malformed request response $input', () {
      expect(() => RideRequestResult.fromWire(input), throwsFormatException);
    });
  }
}
