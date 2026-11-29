import 'dart:async';
import 'dart:io';

import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:logger/logger.dart';

/// Owns one authenticated driver's notification registration and listeners.
class FCMService {
  FCMService({FirebaseMessaging? messaging, FirebaseDatabase? database})
    : _messaging = messaging ?? FirebaseMessaging.instance,
      _database = database ?? FirebaseDatabase.instance;

  final FirebaseMessaging _messaging;
  final FirebaseDatabase _database;
  final Logger _logger = Logger();
  DatabaseReference? _driverRef;
  String? _registeredToken;
  int _generation = 0;
  bool _initialized = false;
  Future<void> _writes = Future.value();
  StreamSubscription<String>? _refreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _messageOpenedSubscription;

  bool get isInitialized => _initialized;

  Future<void> initialize(String driverId) async {
    if (driverId.isEmpty) throw ArgumentError('Driver ID is required');
    final generation = ++_generation;
    _initialized = false;
    await _cancelListeners();
    if (generation != _generation) return;
    _driverRef = _database.ref('drivers/$driverId');
    if (Platform.isIOS) {
      await _messaging.requestPermission(alert: true, badge: true, sound: true);
    }
    final token = await _messaging.getToken();
    if (generation != _generation) return;
    if (token != null) await _writeToken(token, generation);
    if (generation != _generation) return;
    _initialized = true;
    _refreshSubscription = _messaging.onTokenRefresh.listen((token) {
      unawaited(
        _writeToken(token, generation).catchError((Object error) {
          _logger.e('Unable to update notification registration', error: error);
        }),
      );
    });
  }

  Future<String?> getToken() => _messaging.getToken();

  Future<void> _writeToken(String token, int generation) {
    final reference = _driverRef;
    final write = _writes.then((_) async {
      if (generation != _generation || reference == null) return;
      // Retain ownership before awaiting: a failed acknowledgement may still
      // mean the registration was written and needs removal at sign-out.
      _registeredToken = token;
      await reference.update({
        'fcmToken': token,
        'fcmTokenUpdatedAt': ServerValue.timestamp,
      });
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  void setupForegroundMessageHandler(void Function(RemoteMessage) handler) {
    if (!_initialized) return;
    final generation = _generation;
    unawaited(_foregroundSubscription?.cancel());
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (generation == _generation) handler(message);
    });
  }

  void setupMessageOpenedHandler(void Function(RemoteMessage) handler) {
    if (!_initialized) return;
    final generation = _generation;
    unawaited(_messageOpenedSubscription?.cancel());
    _messageOpenedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((
      message,
    ) {
      if (generation == _generation) handler(message);
    });
  }

  static void setupBackgroundMessageHandler(
    Future<void> Function(RemoteMessage) handler,
  ) => FirebaseMessaging.onBackgroundMessage(handler);

  Future<void> _cancelListeners() async {
    final refresh = _refreshSubscription;
    final foreground = _foregroundSubscription;
    final opened = _messageOpenedSubscription;
    _refreshSubscription = null;
    _foregroundSubscription = null;
    _messageOpenedSubscription = null;
    await Future.wait([
      if (refresh != null) refresh.cancel(),
      if (foreground != null) foreground.cancel(),
      if (opened != null) opened.cancel(),
    ]);
  }

  /// Drain writes before removal so a refresh cannot recreate registration.
  /// Errors propagate: authentication must remain until cleanup is confirmed.
  Future<void> deleteFCMToken({String? driverId}) async {
    ++_generation;
    _initialized = false;
    await _cancelListeners();
    await _writes;
    final reference = driverId == null
        ? _driverRef
        : _database.ref('drivers/$driverId');
    final token = _registeredToken ?? await _messaging.getToken();
    if (reference != null && token != null) {
      final result = await reference.runTransaction((value) {
        if (value == null) return Transaction.success(value);
        if (value is! Map) return Transaction.abort();
        final driver = Map<String, dynamic>.from(value);
        // Do not erase a registration installed by another device.
        if (driver['fcmToken'] == token) {
          driver.remove('fcmToken');
          driver.remove('fcmTokenUpdatedAt');
        }
        return Transaction.success(driver);
      }, applyLocally: false);
      if (!result.committed) throw StateError('Notification cleanup failed');
    }
    await _messaging.deleteToken();
    _registeredToken = null;
    _driverRef = null;
  }

  Future<void> dispose() async {
    ++_generation;
    _initialized = false;
    await _cancelListeners();
    await _writes;
  }
}
