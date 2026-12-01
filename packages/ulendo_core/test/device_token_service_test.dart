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
  });
}
