import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';

/// Shell-owned message subscriptions. Registration belongs to the app lifetime.
class FCMService {
  FCMService({
    Stream<RemoteMessage>? foreground,
    Stream<RemoteMessage>? opened,
    Future<RemoteMessage?> Function()? initialMessage,
  }) : _foreground = foreground ?? FirebaseMessaging.onMessage,
       _opened = opened ?? FirebaseMessaging.onMessageOpenedApp,
       _initialMessage =
           initialMessage ?? FirebaseMessaging.instance.getInitialMessage;

  final Stream<RemoteMessage> _foreground;
  final Stream<RemoteMessage> _opened;
  final Future<RemoteMessage?> Function() _initialMessage;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  int _generation = 0;

  Future<RemoteMessage?> getInitialMessage() => _initialMessage();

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
