import 'driver_status.dart';

enum DriverAvailabilityCommand {
  goOnline('goOnlineFunction', DriverStatus.available),
  goOffline('goOfflineFunction', DriverStatus.offline);

  const DriverAvailabilityCommand(this.functionName, this.resultStatus);

  final String functionName;
  final DriverStatus resultStatus;
}
