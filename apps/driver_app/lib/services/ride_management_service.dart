import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/driver_availability_command.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ulendo_models/models/active_trip.dart';

typedef DriverAssignment = ({DriverStatus status, String? rideId});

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
  final FirebaseFirestore? _firestore;

  RideManagementService({
    FirebaseFunctions? functions,
    FirebaseDatabase? database,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) : _functions = functions,
       _database = database,
       _auth = auth,
       _firestore = firestore;

  String get _uid {
    final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
    if (uid == null) throw RideManagementException('Driver not authenticated');
    return uid;
  }

  Stream<bool> watchConnection() => (_database ?? FirebaseDatabase.instance)
      .ref('.info/connected')
      .onValue
      .map((event) => event.snapshot.value == true)
      .distinct();

  /// Read status and pointer together so availability never races assignment.
  Stream<DriverAssignment> watchDriver() async* {
    yield* (_database ?? FirebaseDatabase.instance)
        .ref('drivers/$_uid')
        .onValue
        .map((event) {
          final value = event.snapshot.value;
          if (value == null) {
            return (status: DriverStatus.offline, rideId: null);
          }
          if (value is! Map) {
            throw const FormatException('Invalid driver record');
          }
          final status = DriverStatus.fromWire(value['status']);
          final id = value['activeRideId'];
          if (status == null && value['status'] != null) {
            throw const FormatException('Unknown driver status');
          }
          if (id != null && (id is! String || !_validId(id))) {
            throw const FormatException('Invalid active ride ID');
          }
          final availability = status ?? DriverStatus.offline;
          if (id == null &&
              (availability == DriverStatus.busy ||
                  availability == DriverStatus.offered)) {
            throw const FormatException('Assigned driver is missing a ride ID');
          }
          return (status: availability, rideId: id as String?);
        })
        .distinct();
  }

  Stream<ActiveTrip?> watchTrip(String rideId) async* {
    if (!_validId(rideId)) throw const FormatException('Invalid ride ID');
    final uid = _uid;
    yield* (_database ?? FirebaseDatabase.instance)
        .ref('active_rides/$rideId')
        .onValue
        .map((event) {
          if (event.snapshot.value == null) return null;
          final trip = ActiveTrip.fromWire(event.snapshot.value);
          if (trip.rideId != rideId ||
              trip.driverId != uid ||
              trip.status == RideStatus.requested) {
            throw const FormatException(
              'Ride does not match this driver assignment',
            );
          }
          // GPS publication must not reload routes or reopen offers.
          return trip.copyWith(driverLocation: null);
        })
        .distinct();
  }

  Future<ActiveTrip?> getEndedTrip(String rideId) async {
    if (!_validId(rideId)) throw const FormatException('Invalid ride ID');
    final uid = _uid;
    final snapshot = await (_database ?? FirebaseDatabase.instance)
        .ref('active_rides/$rideId')
        .get();
    if (!snapshot.exists) return null;
    final trip = ActiveTrip.fromWire(snapshot.value);
    if (trip.rideId != rideId ||
        trip.driverId != uid ||
        (trip.status != RideStatus.cancelled &&
            trip.status != RideStatus.expired &&
            trip.status != RideStatus.declined)) {
      throw const FormatException('Invalid ended driver trip');
    }
    return trip;
  }

  Future<ActiveTrip?> getCompletedTrip(String rideId) async {
    if (!_validId(rideId)) throw const FormatException('Invalid ride ID');
    final uid = _uid;
    final snapshot = await (_firestore ?? FirebaseFirestore.instance)
        .collection('rides')
        .doc(rideId)
        .get(const GetOptions(source: Source.server));
    if (!snapshot.exists) return null;
    final trip = ActiveTrip.fromWire(snapshot.data());
    if (trip.rideId != rideId ||
        trip.driverId != uid ||
        trip.status != RideStatus.completed) {
      throw const FormatException('Invalid completed driver trip');
    }
    return trip;
  }

  bool _validId(String id) => RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id);

  bool _signingOut = false;
  Future<void>? _availabilityPending;

  Future<void> goOnline() => _availability(DriverAvailabilityCommand.goOnline);
  Future<void> goOffline() =>
      _availability(DriverAvailabilityCommand.goOffline);

  Future<void> _availability(DriverAvailabilityCommand command) async {
    if (_signingOut) throw RideManagementException('Sign-out is in progress.');
    final pending = _runAvailabilityCommand(command);
    _availabilityPending = pending;
    return pending;
  }

  /// Prevent new commands while offline confirmation and auth cleanup run.
  Future<void> signOutSafely(Future<void> Function() cleanupAndSignOut) async {
    if (_signingOut) throw RideManagementException('Sign-out is in progress.');
    _signingOut = true;
    try {
      try {
        await _availabilityPending;
      } catch (_) {
        // The offline transaction below determines the current server state.
      }
      await _runAvailabilityCommand(DriverAvailabilityCommand.goOffline);
      await cleanupAndSignOut();
    } finally {
      _signingOut = false;
    }
  }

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

  Future<void> declineRide(String rideId) =>
      _runCommand(RideCommand.decline, rideId);

  Future<void> acceptRide(String rideId) =>
      _runCommand(RideCommand.accept, rideId);

  Future<void> arriveAtPickup(String rideId) =>
      _runCommand(RideCommand.arriveAtPickup, rideId);

  Future<void> startRide(String rideId) =>
      _runCommand(RideCommand.start, rideId);

  Future<void> completeRide(String rideId) =>
      _runCommand(RideCommand.complete, rideId);

  Future<void> _runCommand(RideCommand command, String rideId) async {
    if (_signingOut) throw RideManagementException('Sign-out is in progress.');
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
}
