import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulendo_core/messaging/messaging.dart';

void main() {
  test('shell subscriptions dispose without owning registration', () async {
    final foreground = StreamController<RemoteMessage>.broadcast(sync: true);
    final opened = StreamController<RemoteMessage>.broadcast(sync: true);
    final service = FCMService(
      foreground: foreground.stream,
      opened: opened.stream,
    );
    final messages = <RemoteMessage>[];
    service.setupForegroundMessageHandler(messages.add);
    service.setupMessageOpenedHandler(messages.add);
    foreground.add(const RemoteMessage(messageId: 'one'));
    opened.add(const RemoteMessage(messageId: 'two'));
    expect(messages.map((m) => m.messageId), ['one', 'two']);
    await service.dispose();
    foreground.add(const RemoteMessage(messageId: 'late'));
    expect(messages, hasLength(2));
    expect(foreground.hasListener, isFalse);
    expect(opened.hasListener, isFalse);
    await foreground.close();
    await opened.close();
  });
}
