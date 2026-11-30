import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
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
  Completer<void>? _signupReady;

  @override
  Stream<User?> get authStateChanges => super.authStateChanges.asyncMap((
    user,
  ) async {
    final signup = _signupReady;
    if (signup != null) await signup.future;
    return user != null && currentUser?.uid == user.uid ? currentUser : null;
  });

  @override
  Future<UserCredential> signUpWithEmailAndPassword({
    required String email,
    required String password,
  }) => _enroll(
    () => super.signUpWithEmailAndPassword(email: email, password: password),
  );

  // Also resumes enrollment if signup created Auth but lost the backend reply.
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) => _enroll(
    () => super.signInWithEmailAndPassword(email: email, password: password),
  );

  Future<UserCredential> _enroll(
    Future<UserCredential> Function() authenticate,
  ) async {
    final signup = Completer<void>();
    _signupReady = signup;
    try {
      final credential = await authenticate();
      debugPrint('[DriverAuth] Calling registerDriverFunction');
      try {
        await (_functions ?? FirebaseFunctions.instance)
            .httpsCallable('registerDriverFunction')
            .call<void>();
        debugPrint('[DriverAuth] Driver enrollment succeeded');
      } on FirebaseFunctionsException catch (error) {
        debugPrint(
          '[DriverAuth] Driver enrollment failed: '
          'code=${error.code}, message=${error.message}',
        );
        rethrow;
      } catch (error) {
        debugPrint(
          '[DriverAuth] Driver enrollment failed: '
          'unexpected error type=${error.runtimeType}',
        );
        rethrow;
      }
      return credential;
    } catch (_) {
      // A failed enrollment must not enter the app as an approved driver.
      debugPrint('[DriverAuth] Authentication/setup failed; signing out');
      await super.signOut();
      rethrow;
    } finally {
      signup.complete();
      _signupReady = null;
    }
  }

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
