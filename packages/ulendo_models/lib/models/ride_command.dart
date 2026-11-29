import 'ride_status.dart';

/// Each app command fixes its endpoint and expected resulting status together.
enum RideCommand {
  decline('declineRideFunction', RideStatus.declined),
  accept('acceptRideFunction', RideStatus.accepted),
  arriveAtPickup('arriveAtPickupFunction', RideStatus.arrived),
  start('startRideFunction', RideStatus.inProgress),
  complete('completeRideFunction', RideStatus.completed);

  const RideCommand(this.functionName, this.resultStatus);

  final String functionName;
  final RideStatus resultStatus;
}
