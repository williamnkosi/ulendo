import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';

/// Shell-owned message subscriptions. Registration belongs to the app lifetime.
class FCMService {
  FCMService({Stream<RemoteMessage>? foreground, Stream<RemoteMessage>? opened})
    : _foreground = foreground ?? FirebaseMessaging.onMessage,
      _opened = opened ?? FirebaseMessaging.onMessageOpenedApp;
  final Stream<RemoteMessage> _foreground;
  final Stream<RemoteMessage> _opened;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  int _generation = 0;

  void setupForegroundMessageHandler(void Function(RemoteMessage) handler) {
    final generation = _generation;
    unawaited(_foregroundSubscription?.cancel());
    _foregroundSubscription = _foreground.listen((message) {
      if (generation == _generation) handler(message);
    }, onError: (Object _) {});
  }

  void setupMessageOpenedHandler(void Function(RemoteMessage) handler) {
    final generation = _generation;
    unawaited(_openedSubscription?.cancel());
    _openedSubscription = _opened.listen((message) {
      if (generation == _generation) handler(message);
    }, onError: (Object _) {});
  }

  static void setupBackgroundMessageHandler(
    Future<void> Function(RemoteMessage) handler,
  ) => FirebaseMessaging.onBackgroundMessage(handler);
  Future<void> dispose() async {
    ++_generation;
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _foregroundSubscription = null;
    _openedSubscription = null;
  }
}
