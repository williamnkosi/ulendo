import 'package:firebase_auth/firebase_auth.dart';
import 'package:ulendo_core/auth/auth_repository.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

import 'ride_management_service.dart';

/// Confirm offline and unregister notifications while auth is still valid.
class DriverAuthRepository extends AuthRepository {
  DriverAuthRepository({
    required RideManagementService commands,
    required FCMService notifications,
    FirebaseAuth? firebaseAuth,
  }) : _commands = commands,
       _notifications = notifications,
       super(firebaseAuth: firebaseAuth);

  final RideManagementService _commands;
  final FCMService _notifications;

  @override
  Future<void> signOut() => _commands.signOutSafely(() async {
    final uid = currentUser?.uid;
    try {
      await _notifications.deleteFCMToken(driverId: uid);
      await super.signOut();
    } catch (_) {
      // A failed sign-out leaves a usable, offline authenticated session.
      if (uid != null && currentUser?.uid == uid) {
        try {
          await _notifications.initialize(uid);
        } catch (_) {
          // The next initialization or sign-out can retry registration.
        }
      }
      rethrow;
    }
  });
}
