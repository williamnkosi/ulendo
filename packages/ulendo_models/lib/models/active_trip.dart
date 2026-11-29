import 'package:freezed_annotation/freezed_annotation.dart';

import 'location.dart';
import 'ride_status.dart';

part 'active_trip.freezed.dart';

/// Full trip snapshot from active_rides/{rideId}, separate from request results.
@freezed
abstract class ActiveTrip with _$ActiveTrip {
  const factory ActiveTrip({
    required String rideId,
    required String riderId,
    required RideStatus status,
    required Location pickup,
    required Location dropoff,
    String? driverId,
    DriverDetails? driverDetails,
    DriverLocation? driverLocation,
  }) = _ActiveTrip;

  factory ActiveTrip.fromWire(Object? value) {
    final data = _record(value, 'trip');
    final rideId = _identity(data['rideId'], 'rideId');
    final riderId = _identity(data['riderId'], 'riderId');
    final status = RideStatus.fromWire(data['status']);
    if (status == null) throw const FormatException('Unknown trip status');
    final driverId = data['driverId'] == null
        ? null
        : _identity(data['driverId'], 'driverId');
    if (driverId == null &&
        status != RideStatus.requested &&
        status != RideStatus.cancelled &&
        status != RideStatus.expired &&
        status != RideStatus.declined) {
      throw const FormatException('Assigned trip is missing its driver');
    }
    final driverLocation = data['driverLocation'] == null
        ? null
        : DriverLocation.fromWire(data['driverLocation']);
    if (driverLocation != null && driverId == null) {
      throw const FormatException('Driver location has no assigned driver');
    }
    return ActiveTrip(
      rideId: rideId,
      riderId: riderId,
      status: status,
      pickup: _rideLocation(data['pickup']),
      dropoff: _rideLocation(data['dropoff']),
      driverId: driverId,
      driverDetails: DriverDetails.forDriver(data['driverDetails'], driverId),
      driverLocation: driverLocation,
    );
  }
}

/// Identification snapshot supplied by the backend for this assigned driver.
@freezed
abstract class DriverDetails with _$DriverDetails {
  const factory DriverDetails({
    required String driverId,
    required String name,
    required String vehicleMake,
    required String vehicleModel,
    required String vehicleColor,
    required String plate,
  }) = _DriverDetails;

  /// Optional identification must never prevent recovery of the trip itself.
  static DriverDetails? forDriver(Object? value, String? driverId) {
    if (value == null || driverId == null) return null;
    try {
      final data = _record(value, 'driver details');
      if (data['driverId'] != driverId) return null;
      String field(String key, int maxLength) {
        final text = data[key];
        if (text is! String ||
            text.trim().isEmpty ||
            text.trim().length > maxLength) {
          throw const FormatException('Invalid driver details');
        }
        return text.trim();
      }

      return DriverDetails(
        driverId: driverId,
        name: field('name', 100),
        vehicleMake: field('vehicleMake', 50),
        vehicleModel: field('vehicleModel', 50),
        vehicleColor: field('vehicleColor', 50),
        plate: field('plate', 20),
      );
    } on FormatException {
      return null;
    }
  }
}

/// Latest GPS sample on a trip. updatedAt is UTC Unix milliseconds.
@freezed
abstract class DriverLocation with _$DriverLocation {
  const DriverLocation._();

  /// Matches backend location eligibility: 45 seconds old, 5 seconds skew.
  static const maxAge = Duration(seconds: 45);
  static const clockSkew = Duration(seconds: 5);

  bool isRecentAt(DateTime now) {
    final age = now.millisecondsSinceEpoch - updatedAt;
    return updatedAt >= 0 &&
        age >= -clockSkew.inMilliseconds &&
        age <= maxAge.inMilliseconds;
  }

  const factory DriverLocation({
    required double latitude,
    required double longitude,
    required int updatedAt,
  }) = _DriverLocation;

  factory DriverLocation.fromWire(Object? value) {
    final data = _record(value, 'driver location');
    final updatedAt = data['updatedAt'];
    if (updatedAt is! int || updatedAt < 0) {
      throw const FormatException('Invalid location timestamp');
    }
    return DriverLocation(
      latitude: _coordinate(data['latitude'], 90),
      longitude: _coordinate(data['longitude'], 180),
      updatedAt: updatedAt,
    );
  }
}

Map<Object?, Object?> _record(Object? value, String name) {
  if (value is! Map) throw FormatException('Invalid $name record');
  return Map<Object?, Object?>.from(value);
}

String _identity(Object? value, String name) {
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing $name');
  }
  return value;
}

double _coordinate(Object? value, double bound) {
  if (value is! num || !value.isFinite || value.abs() > bound) {
    throw const FormatException('Invalid coordinates');
  }
  return value.toDouble();
}

Location _rideLocation(Object? value) {
  final data = _record(value, 'ride location');
  final address = data['address'];
  if (address is! String || address.trim().isEmpty) {
    throw const FormatException('Missing location address');
  }
  return Location(
    lat: _coordinate(data['latitude'], 90),
    lng: _coordinate(data['longitude'], 180),
    address: address,
  );
}
