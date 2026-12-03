import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/session/driver_session_cubit.dart';
import 'package:driver_app/services/driver_session_validation_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class Repo extends Mock implements DriverSessionValidationRepository {}

void main() {
  late Repo repo;
  setUp(() {
    repo = Repo();
    when(() => repo.currentUid).thenReturn('A');
    when(() => repo.validate())
        .thenAnswer((_) async => DriverSessionValidation.valid);
  });
  test('initial checking', () {
    final cubit = DriverSessionCubit(repo);
    expect(cubit.state, const DriverSessionChecking());
    return cubit.close();
  });
  test(
    'concurrent validation and sign out cannot duplicate recovery',
    () async {
      final pending = Completer<DriverSessionValidation>();
      when(() => repo.validate()).thenAnswer((_) => pending.future);
      final cubit = DriverSessionCubit(repo);
      addTearDown(cubit.close);
      final first = cubit.validate();
      await cubit.validate();
      await cubit.signOut();
      verify(() => repo.validate()).called(1);
      verifyNever(() => repo.recover('A'));
      pending.complete(DriverSessionValidation.valid);
      await first;
      expect(cubit.state, const DriverSessionReady());
    },
  );
  test(
    'failed recovery keeps gate closed and explicit retry recovers',
    () async {
      when(() => repo.validate())
          .thenAnswer((_) async => DriverSessionValidation.invalid);
      when(() => repo.recover('A')).thenThrow(StateError('cleanup failed'));
      final cubit = DriverSessionCubit(repo);
      addTearDown(cubit.close);
      await cubit.validate();
      expect(cubit.state, const DriverSessionFailure());
      expect(repo.currentUid, 'A');
      when(() => repo.recover('A')).thenAnswer((_) async {
        when(() => repo.currentUid).thenReturn(null);
      });
      await cubit.signOut();
      expect(cubit.state, const DriverSessionReady());
      verify(() => repo.recover('A')).called(2);
    },
  );
  test('account switch during recovery cannot open protected gate', () async {
    final pending = Completer<void>();
    when(() => repo.recover('A')).thenAnswer((_) => pending.future);
    final cubit = DriverSessionCubit(repo);
    addTearDown(cubit.close);
    final recovery = cubit.signOut();
    when(() => repo.currentUid).thenReturn('B');
    pending.complete();
    await recovery;
    expect(cubit.state, const DriverSessionFailure());
    verifyNever(() => repo.recover('B'));
  });
  blocTest<DriverSessionCubit, DriverSessionState>(
    'valid restored session',
    build: () => DriverSessionCubit(repo),
    act: (c) => c.validate(),
    expect: () => [const DriverSessionChecking(), const DriverSessionReady()],
  );
  blocTest<DriverSessionCubit, DriverSessionState>(
    'network failure remains unmounted',
    setUp: () => when(() => repo.validate()).thenThrow(StateError('network')),
    build: () => DriverSessionCubit(repo),
    act: (c) => c.validate(),
    expect: () => [const DriverSessionChecking(), const DriverSessionFailure()],
  );
  blocTest<DriverSessionCubit, DriverSessionState>(
    'invalid credentials locally recover',
    setUp: () {
      when(() => repo.validate())
          .thenAnswer((_) async => DriverSessionValidation.invalid);
      when(() => repo.recover('A')).thenAnswer((_) async {
        when(() => repo.currentUid).thenReturn(null);
      });
    },
    build: () => DriverSessionCubit(repo),
    act: (c) => c.validate(),
    expect: () => [const DriverSessionChecking(), const DriverSessionReady()],
    verify: (_) => verify(() => repo.recover('A')).called(1),
  );
  blocTest<DriverSessionCubit, DriverSessionState>(
    'stale account validation fails',
    setUp: () => when(() => repo.validate()).thenAnswer((_) async {
      when(() => repo.currentUid).thenReturn('B');
      return DriverSessionValidation.valid;
    }),
    build: () => DriverSessionCubit(repo),
    act: (c) => c.validate(),
    expect: () => [const DriverSessionChecking(), const DriverSessionFailure()],
  );
  test('late completion after close does not emit', () async {
    final pending = Completer<DriverSessionValidation>();
    when(() => repo.validate()).thenAnswer((_) => pending.future);
    final cubit = DriverSessionCubit(repo);
    final checking = cubit.validate();
    await cubit.close();
    pending.complete(DriverSessionValidation.valid);
    await checking;
    expect(cubit.state, const DriverSessionChecking());
  });
  blocTest<DriverSessionCubit, DriverSessionState>(
    'timeout then retry',
    setUp: () =>
        when(() => repo.validate())
            .thenAnswer((_) => Completer<DriverSessionValidation>().future),
    build: () =>
        DriverSessionCubit(repo, timeout: const Duration(milliseconds: 1)),
    act: (c) async {
      await c.validate();
      when(() => repo.validate())
          .thenAnswer((_) async => DriverSessionValidation.valid);
      await c.validate();
    },
    expect: () => [
      const DriverSessionChecking(),
      const DriverSessionFailure(),
      const DriverSessionChecking(),
      const DriverSessionReady(),
    ],
  );
}
