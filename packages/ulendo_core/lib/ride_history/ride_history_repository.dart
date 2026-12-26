import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ulendo_models/ulendo_models.dart';

enum RideHistoryRole { rider, driver }

abstract interface class RideHistoryRepository {
  Stream<List<RideHistoryItem>> watchCompletedRides({
    required String uid,
    required RideHistoryRole role,
    int limit = 25,
  });

  Future<List<RideHistoryItem>> fetchCompletedRides({
    required String uid,
    required RideHistoryRole role,
    int limit = 25,
  });
}

class FirestoreRideHistoryRepository implements RideHistoryRepository {
  FirestoreRideHistoryRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  static const String _ridesCollection = 'rides';
  final FirebaseFirestore _firestore;

  Query<Map<String, dynamic>> _query({
    required String uid,
    required RideHistoryRole role,
    required int limit,
  }) {
    final field = switch (role) {
      RideHistoryRole.rider => 'riderId',
      RideHistoryRole.driver => 'driverId',
    };
    return _firestore
        .collection(_ridesCollection)
        .where(field, isEqualTo: uid)
        .where('status', isEqualTo: RideStatus.completed.wireValue)
        .orderBy('completedAt', descending: true)
        .limit(limit.clamp(1, 50));
  }

  List<RideHistoryItem> _parseSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final items = <RideHistoryItem>[];
    for (final doc in snapshot.docs) {
      try {
        items.add(RideHistoryItem.fromWire(doc.data()));
      } on FormatException {
        // Skip individual malformed documents so one bad record does not hide history.
      }
    }
    return items;
  }

  @override
  Stream<List<RideHistoryItem>> watchCompletedRides({
    required String uid,
    required RideHistoryRole role,
    int limit = 25,
  }) {
    if (uid.trim().isEmpty) {
      return Stream<List<RideHistoryItem>>.value(const []);
    }
    return _query(
      uid: uid,
      role: role,
      limit: limit,
    ).snapshots().map(_parseSnapshot);
  }

  @override
  Future<List<RideHistoryItem>> fetchCompletedRides({
    required String uid,
    required RideHistoryRole role,
    int limit = 25,
  }) async {
    if (uid.trim().isEmpty) return const [];
    final snapshot = await _query(uid: uid, role: role, limit: limit).get();
    return _parseSnapshot(snapshot);
  }
}
