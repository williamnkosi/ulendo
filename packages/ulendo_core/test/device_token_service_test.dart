import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class _Messaging extends Mock implements FirebaseMessaging {}

class _Settings extends Mock implements NotificationSettings {}

class _Registrations extends Mock implements DeviceRegistrationRepository {}

void main() {
  late _Messaging messaging;
  late _Settings settings;
  late FirebaseDeviceTokenService tokens;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messaging = _Messaging();
    settings = _Settings();
    when(() => settings.authorizationStatus)
        .thenReturn(AuthorizationStatus.authorized);
    when(() => messaging.getNotificationSettings())
        .thenAnswer((_) async => settings);
    when(() => messaging.getToken()).thenAnswer((_) async => 'current');
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => 'apns');
    tokens = FirebaseDeviceTokenService(messaging: messaging);
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('missing APNs has explicit unavailable deletion result', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    await expectLater(
      tokens.delete(),
      throwsA(isA<DeviceTokenSetupUnavailable>()),
    );
    verifyNever(() => messaging.deleteToken());
  });

  test('real native deletion failures propagate when APNs exists', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => messaging.deleteToken()).thenThrow(StateError('native failure'));
    await expectLater(tokens.delete(), throwsStateError);
  });

  test('adapter-backed lifecycle permits recovery before APNs setup', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => messaging.onTokenRefresh)
        .thenAnswer((_) => const Stream.empty());
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    final registration = DeviceRegistration(
      tokens: tokens,
      registrations: _Registrations(),
      currentUid: () => 'A',
      authChanges: const Stream.empty(),
    );
    await registration.prepareForSignOut('A');
    verifyNever(() => messaging.deleteToken());
    verifyNever(() => messaging.getToken());
    await registration.dispose();
  });

  for (final status in [
    AuthorizationStatus.denied,
    AuthorizationStatus.notDetermined,
  ]) {
    test('$status never obtains a token or requests permission', () async {
      when(() => settings.authorizationStatus).thenReturn(status);
      expect(await tokens.acquire(), isNull);
      verifyNever(() => messaging.getToken());
      verifyNever(() => messaging.requestPermission());
    });
  }

  for (final status in [
    AuthorizationStatus.authorized,
    AuthorizationStatus.provisional,
  ]) {
    test('$status can acquire without a permission prompt', () async {
      when(() => settings.authorizationStatus).thenReturn(status);
      expect(await tokens.acquire(), 'current');
      verifyNever(() => messaging.requestPermission());
    });
  }

  test('iOS defers until APNs is ready and retries successfully', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    expect(await tokens.acquire(), isNull);
    verifyNever(() => messaging.getToken());
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => 'apns');
    expect(await tokens.acquire(), 'current');
    verifyNever(() => messaging.requestPermission());
  });

  test('unsupported desktop does not touch the messaging SDK', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(tokens.platform, isNull);
    expect(await tokens.acquire(), isNull);
    verifyZeroInteractions(messaging);
  });

  test('settings failure is retryable without requesting permission', () async {
    when(() => messaging.getNotificationSettings())
        .thenAnswer((_) async => throw StateError('unavailable'));
    await expectLater(tokens.acquire(), throwsStateError);
    when(() => messaging.getNotificationSettings())
        .thenAnswer((_) async => settings);
    expect(await tokens.acquire(), 'current');
    verifyNever(() => messaging.requestPermission());
  });

  test(
    'refresh readiness failures recover without prompting or token acquisition',
    () async {
      final refreshes = StreamController<String>.broadcast(sync: true);
      when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshes.stream);
      final accepted = <String>[];
      final failures = <Object>[];
      final subscription = tokens.refreshes.listen(
        accepted.add,
        onError: failures.add,
      );
      addTearDown(() async {
        await subscription.cancel();
        await refreshes.close();
      });
      when(() => settings.authorizationStatus)
          .thenReturn(AuthorizationStatus.notDetermined);
      refreshes.add('unrequested');
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(accepted, isEmpty);
      expect(failures, hasLength(1));
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      when(() => settings.authorizationStatus)
          .thenReturn(AuthorizationStatus.authorized);
      when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
      refreshes.add('apns-pending');
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(accepted, isEmpty);
      expect(failures, hasLength(2));
      when(() => messaging.getAPNSToken()).thenAnswer((_) async => 'ready');
      refreshes.add('latest');
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(accepted, ['latest']);
      verifyNever(() => messaging.getToken());
      verifyNever(() => messaging.requestPermission());
    },
  );

  test('delayed refresh readiness preserves order and cancellation', () async {
    final refreshes = StreamController<String>.broadcast(sync: true);
    when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshes.stream);
    final ready = Completer<NotificationSettings>();
    when(() => messaging.getNotificationSettings())
        .thenAnswer((_) => ready.future);
    final accepted = <String>[];
    final subscription = tokens.refreshes.listen(accepted.add);
    refreshes.add('older');
    refreshes.add('newer');
    ready.complete(settings);
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(accepted, ['older', 'newer']);
    final pending = Completer<NotificationSettings>();
    when(() => messaging.getNotificationSettings())
        .thenAnswer((_) => pending.future);
    refreshes.add('cancelled');
    await subscription.cancel();
    pending.complete(settings);
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(accepted, ['older', 'newer']);
    await refreshes.close();
  });

  test('refresh cannot bypass denied consent in a live session', () async {
    final refreshes = StreamController<String>.broadcast(sync: true);
    final registrations = _Registrations();
    when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshes.stream);
    when(() => settings.authorizationStatus)
        .thenReturn(AuthorizationStatus.denied);
    when(
      () => registrations.register(
        uid: any(named: 'uid'),
        token: any(named: 'token'),
        registrationId: any(named: 'registrationId'),
        platform: any(named: 'platform'),
        previousToken: any(named: 'previousToken'),
      ),
    ).thenAnswer((_) async {});
    final registration = RiderDeviceRegistration(
      tokens: tokens,
      registrations: registrations,
      currentUid: () => 'A',
      authChanges: const Stream<String?>.empty(),
    );
    addTearDown(() async {
      await registration.dispose();
      await refreshes.close();
    });
    registration.start();
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    refreshes.add('refreshed-without-consent');
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    verifyNever(
      () => registrations.register(
        uid: any(named: 'uid'),
        token: any(named: 'token'),
        registrationId: any(named: 'registrationId'),
        platform: any(named: 'platform'),
        previousToken: any(named: 'previousToken'),
      ),
    );
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    when(() => settings.authorizationStatus)
        .thenReturn(AuthorizationStatus.authorized);
    refreshes.add('refreshed-after-consent');
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    verify(
      () => registrations.register(
        uid: 'A',
        token: 'refreshed-after-consent',
        registrationId: any(named: 'registrationId'),
        platform: 'android',
        previousToken: null,
      ),
    ).called(1);
    expect(registration.status, DeviceRegistrationStatus.registered);
    verifyNever(() => messaging.requestPermission());
  });
}
