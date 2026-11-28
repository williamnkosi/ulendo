import 'package:test/test.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/ride_status.dart';

void main() {
  test('ride statuses match the backend wire contract', () {
    expect(RideStatus.values.map((s) => s.wireValue), [
      'requested',
      'offered',
      'accepted',
      'arrived',
      'in_progress',
      'completed',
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
      'acceptRideFunction',
      'arriveAtPickupFunction',
      'startRideFunction',
      'completeRideFunction',
    ]);
    expect(RideCommand.values.map((c) => c.resultStatus), [
      RideStatus.accepted,
      RideStatus.arrived,
      RideStatus.inProgress,
      RideStatus.completed,
    ]);
  });
}
