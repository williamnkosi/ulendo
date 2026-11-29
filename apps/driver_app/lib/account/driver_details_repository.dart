import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:ulendo_models/ulendo_models.dart';

class DriverDetailsRepository {
  DriverDetailsRepository({FirebaseAuth? auth, FirebaseDatabase? database})
    : _auth = auth ?? FirebaseAuth.instance,
      _database = database ?? FirebaseDatabase.instance;

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  String get driverId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in to update your vehicle.');
    return uid;
  }

  Future<DriverDetails?> load() async {
    final uid = driverId;
    final snapshot = await _database.ref('drivers/$uid/identification').get();
    if (!snapshot.exists) return null;
    final value = snapshot.value;
    if (value is! Map) throw const FormatException('Invalid driver details');
    return DriverDetails.forDriver({...value, 'driverId': uid}, uid);
  }

  Future<void> save(DriverDetails details) async {
    final uid = driverId;
    if (details.driverId != uid) throw StateError('Driver mismatch');
    await _database.ref('drivers/$uid/identification').set({
      'name': details.name,
      'vehicleMake': details.vehicleMake,
      'vehicleModel': details.vehicleModel,
      'vehicleColor': details.vehicleColor,
      'plate': details.plate,
    });
  }
}
