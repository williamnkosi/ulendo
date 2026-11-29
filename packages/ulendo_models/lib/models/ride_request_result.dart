import 'ride_status.dart';

/// The backend acknowledges the request with an ID and an initial status.
final class RideRequestResult {
  const RideRequestResult({required this.rideId, required this.status});

  final String rideId;
  final RideStatus status;

  factory RideRequestResult.fromWire(Object? value) {
    if (value is! Map) {
      throw const FormatException('Invalid ride request response');
    }
    final rideId = value['rideId'];
    final status = RideStatus.fromWire(value['status']);
    if (rideId is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId) ||
        (status != RideStatus.requested && status != RideStatus.offered)) {
      throw const FormatException('Invalid ride request response');
    }
    return RideRequestResult(rideId: rideId, status: status!);
  }
}
