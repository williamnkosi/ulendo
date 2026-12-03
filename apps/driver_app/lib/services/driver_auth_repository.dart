import 'package:cloud_functions/cloud_functions.dart';
import 'package:ulendo_core/auth/auth_repository.dart';
import 'package:ulendo_core/messaging/messaging.dart';

import 'ride_management_service.dart';

/// Offline confirmation and conditional token cleanup precede Auth sign-out.
class DriverAuthRepository extends AuthRepository {
  DriverAuthRepository({
    required this.commands,
    required this.registration,
    super.firebaseAuth,
    this.functions,
  });
  final RideManagementService commands;
  final DeviceRegistration registration;
  final FirebaseFunctions? functions;
  Future<void>? _pendingSignOut;
  @override
  Future<void> signOut() =>
      _pendingSignOut ??= _signOut().whenComplete(() => _pendingSignOut = null);

  Future<void> _signOut() async {
    final uid = currentUser?.uid;
    if (uid == null) return super.signOut();
    final setup = await (functions ?? FirebaseFunctions.instance)
        .httpsCallable('getDriverEnrollmentFunction')
        .call<dynamic>({'accountUid': uid});
    if (currentUser?.uid != uid) throw StateError('Account changed');
    final data = setup.data as Map;
    Future<void> cleanup() async {
      if (currentUser?.uid != uid) throw StateError('Account changed');
      try {
        await registration.prepareForSignOut(uid);
        if (currentUser?.uid != uid) throw StateError('Account changed');
        await super.signOut();
      } catch (_) {
        if (currentUser?.uid == uid) registration.retry();
        rethrow;
      }
    }

    if (data['needsOffline'] == true || data['hasActiveRide'] == true) {
      await commands.signOutSafely(cleanup);
    } else {
      await cleanup();
    }
  }
}
