import 'package:freezed_annotation/freezed_annotation.dart';

import 'active_trip.dart';
import 'location.dart';
import 'ride_status.dart';

part 'ride_history_item.freezed.dart';

/// Completed trip snapshot stored in Firestore `rides/{rideId}`.
@freezed
abstract class RideHistoryItem with _$RideHistoryItem {
  const RideHistoryItem._();

  const factory RideHistoryItem({
    required String rideId,
    required String riderId,
    required String driverId,
    required RideStatus status,
    required Location pickup,
    required Location dropoff,
    required int completedAt,
    int? createdAt,
    int? acceptedAt,
    int? arrivedAt,
    int? startedAt,
    DriverDetails? driverDetails,
  }) = _RideHistoryItem;

  DateTime get completedDateTime =>
      DateTime.fromMillisecondsSinceEpoch(completedAt, isUtc: true).toLocal();

  factory RideHistoryItem.fromWire(Object? value) {
    final data = _record(value, 'ride history');
    final rideId = _identity(data['rideId'], 'rideId');
    final riderId = _identity(data['riderId'], 'riderId');
    final driverId = _identity(data['driverId'], 'driverId');
    final status = RideStatus.fromWire(data['status']);
    if (status != RideStatus.completed) {
      throw const FormatException('Ride history item must be completed');
    }
    final completedAt = _timestamp(data['completedAt'], 'completedAt');
    return RideHistoryItem(
      rideId: rideId,
      riderId: riderId,
      driverId: driverId,
      status: status!,
      pickup: _rideLocation(data['pickup']),
      dropoff: _rideLocation(data['dropoff']),
      completedAt: completedAt,
      createdAt: _optionalTimestamp(data['createdAt'], 'createdAt'),
      acceptedAt: _optionalTimestamp(data['acceptedAt'], 'acceptedAt'),
      arrivedAt: _optionalTimestamp(data['arrivedAt'], 'arrivedAt'),
      startedAt: _optionalTimestamp(data['startedAt'], 'startedAt'),
      driverDetails: DriverDetails.forDriver(data['driverDetails'], driverId),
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

int _timestamp(Object? value, String name) {
  if (value is! int || value < 0) {
    throw FormatException('Invalid $name');
  }
  return value;
}

int? _optionalTimestamp(Object? value, String name) {
  if (value == null) return null;
  return _timestamp(value, name);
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
