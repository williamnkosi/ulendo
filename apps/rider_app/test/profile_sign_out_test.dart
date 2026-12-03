import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/user_data_form/profile_sign_out_button.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

class _Auth extends Mock implements AuthRepository {}

void main() {
  testWidgets('production control awaits the provided auth repository', (
    tester,
  ) async {
    final auth = _Auth();
    final pending = Completer<void>();
    when(() => auth.signOut()).thenAnswer((_) => pending.future);
    await tester.pumpWidget(
      RepositoryProvider<AuthRepository>.value(
        value: auth,
        child: const MaterialApp(home: Scaffold(body: ProfileSignOutButton())),
      ),
    );
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    expect(find.text('Signing out...'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    verify(() => auth.signOut()).called(1);
  });
  testWidgets('failed sign-out shows recovery and permits a successful retry', (
    tester,
  ) async {
    final auth = _Auth();
    when(() => auth.signOut()).thenThrow(StateError('Offline'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ProfileSignOutButton(authRepository: auth)),
      ),
    );
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to sign out. Please try again.'), findsOneWidget);
    when(() => auth.signOut()).thenAnswer((_) async {});
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    verify(() => auth.signOut()).called(2);
  });
}
