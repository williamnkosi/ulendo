import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Setup unavailable is distinct from failure to delete a usable token.
class DeviceTokenSetupUnavailable implements Exception {}

abstract interface class DeviceTokenService {
  String? get platform;
  Stream<String> get refreshes;
  Future<String?> acquire();
  Future<void> delete();
}

/// Reads existing consent only. Permission education belongs to the app.
class FirebaseDeviceTokenService implements DeviceTokenService {
  FirebaseDeviceTokenService({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;
  final FirebaseMessaging _messaging;

  @override
  String? get platform => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => 'android',
          TargetPlatform.iOS => 'ios',
          _ => null,
        };

  @override
  Stream<String> get refreshes => _messaging.onTokenRefresh.asyncMap((
    token,
  ) async {
    if (!await _ready()) {
      // Surface optional unavailability through the lifecycle's stream handler.
      // asyncMap preserves event order and continues after this event's error.
      throw StateError('Notification registration is unavailable');
    }
    return token;
  });

  Future<bool> _ready() async {
    if (platform == null) return false;
    final settings = await _messaging.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    if (platform == 'ios' && await _messaging.getAPNSToken() == null) {
      return false;
    }
    return true;
  }

  @override
  Future<String?> acquire() async {
    if (!await _ready()) return null;
    return _messaging.getToken();
  }

  @override
  Future<void> delete() async {
    if (platform == null ||
        (platform == "ios" && await _messaging.getAPNSToken() == null)) {
      throw DeviceTokenSetupUnavailable();
    }
    await _messaging.deleteToken();
  }
}
