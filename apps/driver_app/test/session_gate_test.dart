import 'dart:async';

import 'package:driver_app/session_gate.dart';
import 'package:driver_app/services/driver_session_validation_repository.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class Auth extends Mock implements FirebaseAuth {}

class Account extends Mock implements User {}

class Messaging extends Mock implements FirebaseMessaging {}

class Api extends Mock implements DeviceRegistrationRepository {}

void main() {
  void testGate(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  late Auth auth;
  late Account user;
  late Messaging messaging;
  late Api api;
  late DeviceRegistration registration;
  late DriverSessionValidationRepository repository;
  String? uid;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    auth = Auth();
    user = Account();
    messaging = Messaging();
    api = Api();
    uid = 'A';
    when(() => user.uid).thenReturn('A');
    when(() => auth.currentUser).thenAnswer((_) => uid == null ? null : user);
    when(() => auth.signOut()).thenAnswer((_) async {
      uid = null;
    });
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    registration = DeviceRegistration(
      tokens: FirebaseDeviceTokenService(messaging: messaging),
      registrations: api,
      currentUid: () => uid,
      authChanges: const Stream.empty(),
    );
    repository = DriverSessionValidationRepository(
      auth: auth,
      registration: registration,
    );
  });
  tearDown(() async {
    await registration.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
  Future<void> mount(WidgetTester tester) {
    // Create the serialized queue in the widget test's fake-async zone.
    registration = DeviceRegistration(
      tokens: FirebaseDeviceTokenService(messaging: messaging),
      registrations: api,
      currentUid: () => uid,
      authChanges: const Stream.empty(),
    );
    repository = DriverSessionValidationRepository(
      auth: auth,
      registration: registration,
    );
    return tester.pumpWidget(
      MaterialApp(
        home: DriverSessionGate(
          repository: repository,
          onValidated: registration.start,
          child: const Text('Protected'),
        ),
      ),
    );
  }

  test('repository invalid recovery contract', () async {
    when(() => user.reload())
        .thenThrow(FirebaseAuthException(code: 'user-disabled'));
    expect(await repository.validate(), DriverSessionValidation.invalid);
    await repository.recover('A');
    expect(uid, isNull);
  });
  for (final code in [
    'user-disabled',
    'user-not-found',
    'user-token-expired',
    'invalid-user-token',
  ]) {
    testGate('$code recovers with absent APNs before registration starts', (
      tester,
    ) async {
      when(() => user.reload()).thenThrow(FirebaseAuthException(code: code));
      await mount(tester);
      await tester.pumpAndSettle();
      verify(() => auth.signOut()).called(1);
      expect(find.text('Protected'), findsOneWidget);
      verifyNever(() => messaging.deleteToken());
      verifyNever(() => messaging.getToken());
      verifyZeroInteractions(api);
    });
  }
  testGate('protected UI and registration wait for delayed reload', (
    tester,
  ) async {
    final reload = Completer<void>();
    when(() => user.reload()).thenAnswer((_) => reload.future);
    await mount(tester);
    expect(find.text('Protected'), findsNothing);
    verifyZeroInteractions(messaging);
    uid = null;
    reload.complete();
    await tester.pumpAndSettle();
    expect(find.text('Protected'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Protected'), findsOneWidget);
  });
  testGate(
    'retryable network failure offers local recovery without enrollment',
    (tester) async {
      when(() => user.reload())
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      await mount(tester);
      await tester.pumpAndSettle();
      expect(find.text('Protected'), findsNothing);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Protected'), findsOneWidget);
      verifyZeroInteractions(api);
    },
  );
}
