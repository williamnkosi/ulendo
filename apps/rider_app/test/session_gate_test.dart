import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:ulendo_core/messaging/messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/session_gate.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

class _Auth extends Mock implements FirebaseAuth {}

class _User extends Mock implements User {}

class _Repository extends Mock implements AuthRepository {}

class _Messaging extends Mock implements FirebaseMessaging {}

class _Registrations extends Mock implements DeviceRegistrationRepository {}

void main() {
  late FirebaseAuth auth;
  late User user;

  testWidgets('adapter-backed invalid session recovers without APNs setup', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messaging = _Messaging();
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    final registrations = _Registrations();
    final lifecycle = RiderDeviceRegistration(
      tokens: FirebaseDeviceTokenService(messaging: messaging),
      registrations: registrations,
      currentUid: () => auth.currentUser?.uid,
      authChanges: const Stream.empty(),
    );
    addTearDown(lifecycle.dispose);
    final repository = AuthRepository(
      firebaseAuth: auth,
      beforeSignOut: lifecycle.prepareForSignOut,
    );
    when(() => user.reload())
        .thenThrow(FirebaseAuthException(code: 'user-disabled'));
    when(() => auth.signOut()).thenAnswer((_) async {
      when(() => auth.currentUser).thenReturn(null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: RiderSessionGate(
          auth: auth,
          authRepository: repository,
          onValidated: lifecycle.start,
          child: const Text('Recovered'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Recovered'), findsOneWidget);
    verify(() => auth.signOut()).called(1);
    verifyNever(() => messaging.deleteToken());
    verifyNever(() => messaging.getToken());
    verifyZeroInteractions(registrations);
    debugDefaultTargetPlatformOverride = null;
  });

  setUp(() {
    auth = _Auth();
    user = _User();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('rider');
    when(() => auth.signOut()).thenAnswer((_) async {});
  });

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: RiderSessionGate(auth: auth, child: const Text('Protected screen')),
    ),
  );

  testWidgets('signed-out startup does not reload a user', (tester) async {
    when(() => auth.currentUser).thenReturn(null);
    await mount(tester);
    await tester.pump();
    expect(find.text('Protected screen'), findsOneWidget);
    verifyNever(() => user.reload());
  });

  testWidgets('slow validation shows UI and times out with retry', (
    tester,
  ) async {
    final pending = Completer<void>();
    when(() => user.reload()).thenAnswer((_) => pending.future);
    await mount(tester);
    expect(find.text('Checking your session...'), findsOneWidget);
    expect(find.text('Protected screen'), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    pending.complete();
    await tester.pump();
    expect(find.text('Protected screen'), findsNothing);
    when(() => user.reload()).thenAnswer((_) async {});
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Protected screen'), findsOneWidget);
  });

  for (final code in [
    'user-disabled',
    'user-not-found',
    'user-token-expired',
    'invalid-user-token',
  ]) {
    testWidgets('$code clears the cached session', (tester) async {
      when(() => user.reload()).thenThrow(FirebaseAuthException(code: code));
      await mount(tester);
      await tester.pumpAndSettle();
      verify(() => auth.signOut()).called(1);
      expect(find.text('Protected screen'), findsOneWidget);
    });
  }

  testWidgets('network failure offers sign-out recovery', (tester) async {
    when(() => user.reload())
        .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.text('Protected screen'), findsNothing);
    verifyNever(() => auth.signOut());
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    verify(() => auth.signOut()).called(1);
    expect(find.text('Protected screen'), findsOneWidget);
  });

  testWidgets(
    'invalid restored session uses local cleanup hook before recovery',
    (tester) async {
      final repository = _Repository();
      final cleanup = Completer<void>();
      when(() => repository.signOut()).thenAnswer((_) => cleanup.future);
      when(() => user.reload())
          .thenThrow(FirebaseAuthException(code: 'user-disabled'));
      var starts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RiderSessionGate(
            auth: auth,
            authRepository: repository,
            onValidated: () => starts++,
            child: const Text('Ready'),
          ),
        ),
      );
      await tester.pump();
      expect(starts, 0);
      verifyNever(() => auth.signOut());
      cleanup.complete();
      await tester.pumpAndSettle();
      verify(() => repository.signOut()).called(1);
      expect(starts, 1);
    },
  );
  testWidgets('registration waits for session validation', (tester) async {
    final pending = Completer<void>();
    when(() => user.reload()).thenAnswer((_) => pending.future);
    var starts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RiderSessionGate(
          auth: auth,
          onValidated: () => starts++,
          child: const Text('Ready'),
        ),
      ),
    );
    expect(starts, 0);
    pending.complete();
    await tester.pumpAndSettle();
    expect(starts, 1);
  });

  testWidgets('explicit recovery uses shared auth cleanup and retries errors', (
    tester,
  ) async {
    final repository = _Repository();
    when(() => repository.signOut()).thenThrow(StateError('cleanup failed'));
    when(() => user.reload())
        .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
    await tester.pumpWidget(
      MaterialApp(
        home: RiderSessionGate(
          auth: auth,
          authRepository: repository,
          child: const Text('Ready'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsNothing);
    verifyNever(() => auth.signOut());
    when(() => repository.signOut()).thenAnswer((_) async {});
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    verify(() => repository.signOut()).called(2);
    expect(find.text('Ready'), findsOneWidget);
  });
}
