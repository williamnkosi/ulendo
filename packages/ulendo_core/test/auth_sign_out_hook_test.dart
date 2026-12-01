import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

void main() {
  late MockAuth auth;
  late MockUser user;
  setUp(() {
    auth = MockAuth();
    user = MockUser();
    when(() => user.uid).thenReturn('A');
    when(() => auth.currentUser).thenReturn(user);
    when(() => auth.signOut()).thenAnswer((_) async {});
  });
  test('awaits cleanup before SDK sign out', () async {
    final cleanup = Completer<void>();
    final repository = AuthRepository(
      firebaseAuth: auth,
      beforeSignOut: (uid) {
        expect(uid, 'A');
        return cleanup.future;
      },
    );
    final result = repository.signOut();
    verifyNever(() => auth.signOut());
    cleanup.complete();
    await result;
    verify(() => auth.signOut()).called(1);
  });
  test('cleanup failure preserves credentials and permits retry', () async {
    var fail = true;
    final repository = AuthRepository(
      firebaseAuth: auth,
      beforeSignOut: (_) async {
        if (fail) throw StateError('offline');
      },
    );
    await expectLater(repository.signOut(), throwsStateError);
    verifyNever(() => auth.signOut());
    fail = false;
    await repository.signOut();
    verify(() => auth.signOut()).called(1);
  });
  test('account changed during cleanup never signs new user out', () async {
    final repository = AuthRepository(
      firebaseAuth: auth,
      beforeSignOut: (_) async {
        when(() => auth.currentUser).thenReturn(null);
      },
    );
    await expectLater(repository.signOut(), throwsStateError);
    verifyNever(() => auth.signOut());
  });
  test('default driver compatible hookless sign out', () async {
    await AuthRepository(firebaseAuth: auth).signOut();
    verify(() => auth.signOut()).called(1);
  });
}
