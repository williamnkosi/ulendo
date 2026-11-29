import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/driver_availability_command.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';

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
  final FirebaseAuth? _auth;

  RideManagementService({
    FirebaseFunctions? functions,
    FirebaseDatabase? database,
    FirebaseAuth? auth,
  }) : _functions = functions,
       _database = database,
       _auth = auth;

  /// Follow assignment changes and emit each offered ride once, without FCM.
  Stream<RideNotificationMessage> watchRideOffers() {
    late StreamController<RideNotificationMessage> output;
    StreamSubscription<DatabaseEvent>? pointerSubscription;
    StreamSubscription<DatabaseEvent>? rideSubscription;
    String? activeId;
    String? offeredId;
    var generation = 0;
    var closed = false;

    void fail(Object error, StackTrace stack) {
      if (!closed) output.addError(error, stack);
    }

    output = StreamController<RideNotificationMessage>(
      onListen: () {
        final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
        if (uid == null) {
          output.addError(RideManagementException('Driver not authenticated'));
          return;
        }
        final db = _database ?? FirebaseDatabase.instance;
        pointerSubscription = db
            .ref('drivers/$uid/activeRideId')
            .onValue
            .listen((event) async {
              try {
                final id = event.snapshot.value;
                if (id != null &&
                    (id is! String ||
                        !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id))) {
                  throw RideManagementException('Invalid active ride ID');
                }
                if (id == activeId) return;
                activeId = id as String?;
                offeredId = null;
                final token = ++generation;
                final previous = rideSubscription;
                rideSubscription = null;
                await previous?.cancel();
                if (closed || token != generation || id == null) return;
                rideSubscription = db
                    .ref('active_rides/$id')
                    .onValue
                    .listen(
                      (rideEvent) {
                        if (closed || token != generation) return;
                        final data = rideEvent.snapshot.value;
                        if (data == null) return;
                        if (data is! Map ||
                            data['rideId'] != id ||
                            data['driverId'] != uid) {
                          output.addError(
                            RideManagementException(
                              'Ride does not match the driver assignment',
                            ),
                          );
                          return;
                        }
                        if (RideStatus.fromWire(data['status']) !=
                                RideStatus.offered ||
                            offeredId == id)
                          return;
                        offeredId = id;
                        output.add(RideNotificationMessage(rideId: id));
                      },
                      onError: (Object error, StackTrace stack) {
                        if (token == generation) fail(error, stack);
                      },
                    );
              } catch (error, stack) {
                fail(error, stack);
              }
            }, onError: fail);
      },
      onCancel: () async {
        closed = true;
        generation++;
        await pointerSubscription?.cancel();
        await rideSubscription?.cancel();
      },
    );
    return output.stream;
  }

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
      final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
      if (uid == null)
        throw RideManagementException('Driver not authenticated');
      final db = _database ?? FirebaseDatabase.instance;
      final snapshot = await db.ref('active_rides/$rideId').get();
      if (!snapshot.exists) return null;
      final pointer = await db.ref('drivers/$uid/activeRideId').get();
      final data = Map<String, dynamic>.from(snapshot.value as Map);
      if (pointer.value != rideId ||
          data['driverId'] != uid ||
          RideStatus.fromWire(data['status']) != RideStatus.offered)
        return null;
      return data;
    } catch (_) {
      throw RideManagementException('Unable to load ride details');
    }
  }
}
