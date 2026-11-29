import 'package:test/test.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/driver_availability_command.dart';

void main() {
  test('availability commands match backend endpoints and statuses', () {
    expect(DriverAvailabilityCommand.goOnline.functionName, 'goOnlineFunction');
    expect(
      DriverAvailabilityCommand.goOnline.resultStatus,
      DriverStatus.available,
    );
    expect(
      DriverAvailabilityCommand.goOffline.functionName,
      'goOfflineFunction',
    );
    expect(
      DriverAvailabilityCommand.goOffline.resultStatus,
      DriverStatus.offline,
    );
    for (final status in DriverStatus.values) {
      expect(DriverStatus.fromWire(status.wireValue), status);
    }
    expect(DriverStatus.fromWire('on_ride'), isNull);
  });
  test('ride statuses match the backend wire contract', () {
    expect(RideStatus.values.map((s) => s.wireValue), [
      'requested',
      'offered',
      'accepted',
      'arrived',
      'in_progress',
      'completed',
      'cancelled',
      'expired',
      'declined',
    ]);
    for (final status in RideStatus.values) {
      expect(RideStatus.fromWire(status.wireValue), status);
    }
    expect(RideStatus.fromWire('in_transit'), isNull);
    expect(RideStatus.fromWire(null), isNull);
    expect(RideStatus.fromWire(1), isNull);
  });

  test('commands bind the right endpoint to its resulting status', () {
    expect(RideCommand.values.map((c) => c.functionName), [
      'declineRideFunction',
      'acceptRideFunction',
      'arriveAtPickupFunction',
      'startRideFunction',
      'completeRideFunction',
    ]);
    expect(RideCommand.values.map((c) => c.resultStatus), [
      RideStatus.declined,
      RideStatus.accepted,
      RideStatus.arrived,
      RideStatus.inProgress,
      RideStatus.completed,
    ]);
  });
}
