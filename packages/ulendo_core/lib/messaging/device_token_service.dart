import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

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
  Stream<String> get refreshes => _messaging.onTokenRefresh;

  @override
  Future<String?> acquire() async {
    if (platform == null) return null;
    final settings = await _messaging.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return null;
    }
    if (platform == 'ios' && await _messaging.getAPNSToken() == null) {
      return null;
    }
    return _messaging.getToken();
  }

  @override
  Future<void> delete() => _messaging.deleteToken();
}
