import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/home/driver_gps_cubit.dart';
import 'package:driver_app/services/driver_gps_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockGpsRepository extends Mock implements DriverGpsRepository {}

void main() {
  late MockGpsRepository repository;
  setUp(() {
    repository = MockGpsRepository();
    when(() => repository.watchEnabled())
        .thenAnswer((_) => const Stream<bool>.empty());
  });
  blocTest<DriverGpsCubit, DriverGpsState>(
    'reports available GPS',
    build: () {
      when(() => repository.isEnabled()).thenAnswer((_) async => true);
      return DriverGpsCubit(repository);
    },
    act: (bloc) => bloc.start(),
    expect: () => [const DriverGpsAvailable()],
  );
  blocTest<DriverGpsCubit, DriverGpsState>(
    'reports disabled GPS',
    build: () {
      when(() => repository.isEnabled()).thenAnswer((_) async => false);
      return DriverGpsCubit(repository);
    },
    act: (bloc) => bloc.start(),
    expect: () => [const DriverGpsUnavailable()],
  );
  blocTest<DriverGpsCubit, DriverGpsState>(
    'failed checks do not imply readiness',
    build: () {
      when(() => repository.isEnabled()).thenThrow(StateError('unavailable'));
      return DriverGpsCubit(repository);
    },
    act: (bloc) => bloc.start(),
    expect: () => [const DriverGpsFailure()],
  );
  test('a stale check cannot override a newer service event; close cancels subscription', () async {
    final states = StreamController<bool>();
    final check = Completer<bool>();
    when(() => repository.watchEnabled()).thenAnswer((_) => states.stream);
    when(() => repository.isEnabled()).thenAnswer((_) => check.future);
    final cubit = DriverGpsCubit(repository)..start();
    states.add(false);
    await Future<void>.delayed(Duration.zero);
    check.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state, const DriverGpsUnavailable());
    await cubit.close();
    expect(states.hasListener, isFalse);
    await states.close();
  });
}
