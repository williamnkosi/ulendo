import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/account/account_sign_out_cubit.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late _MockAuthRepository authRepository;

  setUp(() {
    authRepository = _MockAuthRepository();
  });

  test('initial state is idle', () {
    final cubit = AccountSignOutCubit(authRepository: authRepository);
    expect(cubit.state, const AccountSignOutState.idle());
    return cubit.close();
  });

  blocTest<AccountSignOutCubit, AccountSignOutState>(
    'emits signingOut then signedOut on success',
    build: () {
      when(() => authRepository.signOut()).thenAnswer((_) async {});
      return AccountSignOutCubit(authRepository: authRepository);
    },
    act: (cubit) => cubit.signOut(),
    expect: () => const [
      AccountSignOutState.signingOut(),
      AccountSignOutState.signedOut(),
    ],
    verify: (_) {
      verify(() => authRepository.signOut()).called(1);
    },
  );

  blocTest<AccountSignOutCubit, AccountSignOutState>(
    'emits failure on signOut error and supports retry',
    build: () {
      var calls = 0;
      when(() => authRepository.signOut()).thenAnswer((_) async {
        calls++;
        if (calls == 1) {
          throw StateError('Network error');
        }
      });
      return AccountSignOutCubit(authRepository: authRepository);
    },
    act: (cubit) async {
      await cubit.signOut();
      await cubit.signOut();
    },
    expect: () => const [
      AccountSignOutState.signingOut(),
      AccountSignOutState.failure('Unable to sign out. Please try again.'),
      AccountSignOutState.signingOut(),
      AccountSignOutState.signedOut(),
    ],
    verify: (_) {
      verify(() => authRepository.signOut()).called(2);
    },
  );

  blocTest<AccountSignOutCubit, AccountSignOutState>(
    'emits failure when signOut times out',
    build: () {
      when(() => authRepository.signOut())
          .thenAnswer((_) => Completer<void>().future);
      return AccountSignOutCubit(
        authRepository: authRepository,
        timeout: const Duration(milliseconds: 20),
      );
    },
    act: (cubit) => cubit.signOut(),
    wait: const Duration(milliseconds: 50),
    expect: () => const [
      AccountSignOutState.signingOut(),
      AccountSignOutState.failure('Unable to sign out. Please try again.'),
    ],
  );

  test('ignores concurrent signOut calls while signing out', () async {
    final pending = Completer<void>();
    when(() => authRepository.signOut()).thenAnswer((_) => pending.future);
    final cubit = AccountSignOutCubit(authRepository: authRepository);
    addTearDown(cubit.close);

    final first = cubit.signOut();
    final second = cubit.signOut();
    expect(cubit.state, const AccountSignOutState.signingOut());

    pending.complete();
    await Future.wait([first, second]);

    expect(cubit.state, const AccountSignOutState.signedOut());
    verify(() => authRepository.signOut()).called(1);
  });
}
