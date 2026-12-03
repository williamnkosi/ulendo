import 'package:firebase_auth/firebase_auth.dart';
import 'package:ulendo_core/messaging/messaging.dart';

enum DriverSessionValidation { valid, signedOut, invalid }

/// Validates restored credentials without enrollment or live ride mutations.
class DriverSessionValidationRepository {
  DriverSessionValidationRepository({
    required this.auth,
    required this.registration,
  });
  final FirebaseAuth auth;
  final DeviceRegistration registration;
  String? get currentUid => auth.currentUser?.uid;
  Future<DriverSessionValidation> validate() async {
    final user = auth.currentUser;
    if (user == null) return DriverSessionValidation.signedOut;
    try {
      await user.reload();
    } on FirebaseAuthException catch (error) {
      if (currentUid != user.uid) throw StateError('Account changed');
      if (const {
        'user-disabled',
        'user-not-found',
        'user-token-expired',
        'invalid-user-token',
      }.contains(error.code)) {
        return DriverSessionValidation.invalid;
      }
      rethrow;
    }
    if (currentUid != user.uid) throw StateError('Account changed');
    return DriverSessionValidation.valid;
  }

  Future<void> recover(String? uid) async {
    if (currentUid != uid) throw StateError('Account changed');
    if (uid != null) await registration.prepareForSignOut(uid);
    if (currentUid != uid) throw StateError('Account changed');
    await auth.signOut();
  }
}
