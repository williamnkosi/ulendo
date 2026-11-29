import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/driver_availability_command.dart';
import 'package:ulendo_models/models/driver_status.dart';

/// A backend command failed or returned an unexpected result.
class RideManagementException implements Exception {
  final String message;
  final String? code;

  RideManagementException(this.message, {this.code});

  @override
  String toString() => message;
}

/// Calls ride commands and reads live ride details.
/// All lifecycle mutations are owned by the backend.
class RideManagementService {
  final FirebaseFunctions? _functions;
  final FirebaseDatabase? _database;

  RideManagementService({
    FirebaseFunctions? functions,
    FirebaseDatabase? database,
  }) : _functions = functions,
       _database = database;

  Future<void> goOnline() =>
      _runAvailabilityCommand(DriverAvailabilityCommand.goOnline);

  Future<void> goOffline() =>
      _runAvailabilityCommand(DriverAvailabilityCommand.goOffline);

  Future<void> _runAvailabilityCommand(
    DriverAvailabilityCommand command,
  ) async {
    try {
      final result = await (_functions ?? FirebaseFunctions.instance)
          .httpsCallable(command.functionName)
          .call<dynamic>();
      final data = result.data;
      if (data is! Map ||
          data['driverId'] is! String ||
          (data['driverId'] as String).isEmpty ||
          DriverStatus.fromWire(data['status']) != command.resultStatus) {
        throw RideManagementException('Unexpected availability response');
      }
    } on FirebaseFunctionsException catch (error) {
      throw RideManagementException(
        error.message ?? 'Unable to change availability',
        code: error.code,
      );
    }
  }

  Future<void> acceptRide(String rideId) =>
      _runCommand(RideCommand.accept, rideId);

  Future<void> arriveAtPickup(String rideId) =>
      _runCommand(RideCommand.arriveAtPickup, rideId);

  Future<void> startRide(String rideId) =>
      _runCommand(RideCommand.start, rideId);

  Future<void> completeRide(String rideId) =>
      _runCommand(RideCommand.complete, rideId);

  Future<void> _runCommand(RideCommand command, String rideId) async {
    if (rideId.trim().isEmpty) {
      throw RideManagementException('No active ride', code: 'invalid-argument');
    }
    try {
      final callable = (_functions ?? FirebaseFunctions.instance).httpsCallable(
        command.functionName,
      );
      final result = await callable.call<dynamic>({'rideId': rideId});
      final data = result.data;
      if (data is! Map ||
          data['rideId'] != rideId ||
          RideStatus.fromWire(data['status']) != command.resultStatus) {
        throw RideManagementException('Unexpected ride response');
      }
    } on FirebaseFunctionsException catch (error) {
      throw RideManagementException(
        error.message ?? 'Unable to update ride',
        code: error.code,
      );
    }
  }

  Future<Map<String, dynamic>?> getRideDetails(String rideId) async {
    try {
      final snapshot = await (_database ?? FirebaseDatabase.instance)
          .ref('active_rides/$rideId')
          .get();
      if (!snapshot.exists) return null;
      return Map<String, dynamic>.from(snapshot.value as Map);
    } catch (_) {
      throw RideManagementException('Unable to load ride details');
    }
  }
}
