import 'package:geolocator/geolocator.dart';

class DriverGpsRepository {
  Future<bool> isEnabled() => Geolocator.isLocationServiceEnabled();
  Stream<bool> watchEnabled() => Geolocator.getServiceStatusStream().map(
    (status) => status == ServiceStatus.enabled,
  );
  Future<bool> openSettings() => Geolocator.openLocationSettings();
}
