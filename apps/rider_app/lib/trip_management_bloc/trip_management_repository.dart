import 'package:equatable/equatable.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/ride_request_result.dart';
import 'package:ulendo_models/models/rider_command.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

/// Rider commands and backend-confirmed trip tracking.
abstract class TripManagementRepository extends Equatable {
  /// Emits the initial assignment and subsequent changes; null means no ride.
  Stream<String?> watchActiveRideId();

  /// Decodes the initial live record and subsequent status/location updates.
  Stream<ActiveTrip?> watchTrip({required String rideId});

  /// Completion must be confirmed by the backend's saved history record.
  Future<ActiveTrip> getCompletedTrip({required String rideId});
  Future<ActiveTrip> getEndedTrip({required String rideId});

  /// Reads the current ride for recovery, including a still-active phase.
  Future<ActiveTrip> getTrip({required String rideId});
  Future<void> cancelTrip({required String rideId});

  /// Request a new trip
  Future<RideRequestResult> requestTrip({
    required Location pickup,
    required Location dropoff,
  });
}

/// Concrete implementation of TripManagementRepository
class TripManagementRepositoryImpl extends TripManagementRepository {
  final FirebaseFunctions _functions;
  final FirebaseDatabase? _database;
  final FirebaseAuth? _auth;
  final FirebaseFirestore? _firestore;

  TripManagementRepositoryImpl({
    FirebaseFunctions? functions,
    FirebaseDatabase? database,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) : _functions = functions ?? FirebaseFunctions.instance,
       _database = database,
       _auth = auth,
       _firestore = firestore;

  @override
  Future<ActiveTrip> getCompletedTrip({required String rideId}) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId)) {
      throw const FormatException('Invalid ride ID');
    }
    final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
    if (uid == null) throw StateError('Sign in to view your completed ride');
    final snapshot = await (_firestore ?? FirebaseFirestore.instance)
        .collection('rides')
        .doc(rideId)
        .get(const GetOptions(source: Source.server));
    final trip = ActiveTrip.fromWire(snapshot.data());
    if (trip.rideId != rideId ||
        trip.riderId != uid ||
        trip.status != RideStatus.completed) {
      throw const FormatException('Invalid completed ride');
    }
    return trip;
  }

  @override
  Future<ActiveTrip> getEndedTrip({required String rideId}) async {
    final trip = await getTrip(rideId: rideId);
    if (trip.status != RideStatus.cancelled &&
        trip.status != RideStatus.expired &&
        trip.status != RideStatus.declined) {
      throw const FormatException('Ride outcome is not confirmed');
    }
    return trip;
  }

  @override
  Future<ActiveTrip> getTrip({required String rideId}) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId)) {
      throw const FormatException('Invalid ride ID');
    }
    final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
    if (uid == null) throw StateError('Sign in to view your ride');
    final snapshot = await (_database ?? FirebaseDatabase.instance)
        .ref('active_rides/$rideId')
        .get();
    final trip = ActiveTrip.fromWire(snapshot.value);
    if (trip.rideId != rideId || trip.riderId != uid) {
      throw const FormatException('Ride does not match this assignment');
    }
    return trip;
  }

  @override
  Future<void> cancelTrip({required String rideId}) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId)) {
      throw const FormatException('Invalid ride ID');
    }
    final result = await _functions
        .httpsCallable('cancelRideFunction')
        .call<dynamic>({'rideId': rideId});
    final data = result.data;
    if (data is! Map ||
        data['rideId'] != rideId ||
        ![
          RideStatus.cancelled,
          RideStatus.expired,
        ].contains(RideStatus.fromWire(data['status']))) {
      throw const FormatException('Invalid cancellation response');
    }
  }

  @override
  Stream<String?> watchActiveRideId() async* {
    final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
    if (uid == null) throw StateError('Sign in to follow your ride');
    yield* (_database ?? FirebaseDatabase.instance)
        .ref('riderState/$uid/activeRideId')
        .onValue
        .map((event) {
          final value = event.snapshot.value;
          if (value == null) return null;
          if (value is! String ||
              !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(value)) {
            throw const FormatException('Invalid active ride ID');
          }
          return value;
        })
        .distinct();
  }

  @override
  List<Object?> get props => [_functions];

  @override
  Stream<ActiveTrip?> watchTrip({required String rideId}) async* {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId)) {
      throw const FormatException('Invalid ride ID');
    }
    final uid = (_auth ?? FirebaseAuth.instance).currentUser?.uid;
    if (uid == null) throw StateError('Sign in to follow your ride');
    yield* (_database ?? FirebaseDatabase.instance)
        .ref('active_rides/$rideId')
        .onValue
        .map((event) {
          final data = event.snapshot.value;
          if (data == null) return null;
          final trip = ActiveTrip.fromWire(data);
          if (trip.rideId != rideId || trip.riderId != uid) {
            throw const FormatException('Ride does not match this assignment');
          }
          return trip;
        })
        .distinct();
  }

  @override
  Future<RideRequestResult> requestTrip({
    required Location pickup,
    required Location dropoff,
  }) async {
    try {
      final callable = _functions.httpsCallable(
        RiderCommand.requestRide.functionName,
      );
      final response = await callable.call({
        'pickup': {
          'latitude': pickup.lat,
          'longitude': pickup.lng,
          'address': pickup.address,
        },
        'dropoff': {
          'latitude': dropoff.lat,
          'longitude': dropoff.lng,
          'address': dropoff.address,
        },
      });

      return RideRequestResult.fromWire(response.data);
    } catch (e) {
      throw Exception('Failed to request trip: $e');
    }
  }
}
