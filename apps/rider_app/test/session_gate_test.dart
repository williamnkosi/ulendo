import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/session_gate.dart';

class _Auth extends Mock implements FirebaseAuth {}

class _User extends Mock implements User {}

void main() {
  late FirebaseAuth auth;
  late User user;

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
}
