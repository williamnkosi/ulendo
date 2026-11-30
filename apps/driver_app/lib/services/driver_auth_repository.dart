import 'package:cloud_functions/cloud_functions.dart';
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
    FirebaseFunctions? functions,
  }) : _commands = commands,
       _notifications = notifications,
       _functions = functions,
       super(firebaseAuth: firebaseAuth);

  final RideManagementService _commands;
  final FCMService _notifications;
  final FirebaseFunctions? _functions;
  @override
  Future<void> signOut() async {
    final setup = await (_functions ?? FirebaseFunctions.instance)
        .httpsCallable('getDriverEnrollmentFunction')
        .call<dynamic>({'accountUid': currentUser?.uid});
    final data = setup.data as Map;
    if (data['needsOffline'] != true && data['hasActiveRide'] != true) {
      // This account has not entered driver services yet.
      await super.signOut();
      return;
    }
    await _commands.signOutSafely(() async {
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
}
