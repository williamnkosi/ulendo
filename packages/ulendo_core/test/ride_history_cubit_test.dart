import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';

class _MockRideHistoryRepository extends Mock
    implements RideHistoryRepository {}

void main() {
  const sampleRide = RideHistoryItem(
    rideId: 'ride-1',
    riderId: 'rider-1',
    driverId: 'driver-1',
    status: RideStatus.completed,
    pickup: Location(lat: -13.9626, lng: 33.7741, address: 'Area 3, Lilongwe'),
    dropoff: Location(
      lat: -13.9833,
      lng: 33.7833,
      address: 'City Centre, Lilongwe',
    ),
    completedAt: 1764772200000,
  );

  late _MockRideHistoryRepository repository;

  setUp(() {
    repository = _MockRideHistoryRepository();
  });

  test('initial state is initial', () {
    final cubit = RideHistoryCubit(
      repository: repository,
      role: RideHistoryRole.rider,
    );
    expect(cubit.state, const RideHistoryState.initial());
    return cubit.close();
  });

  blocTest<RideHistoryCubit, RideHistoryState>(
    'emits loading then loaded when watch emits rides',
    build: () {
      when(
        () => repository.watchCompletedRides(
          uid: 'rider-1',
          role: RideHistoryRole.rider,
          limit: 25,
        ),
      ).thenAnswer((_) => Stream.value(const [sampleRide]));
      return RideHistoryCubit(
        repository: repository,
        role: RideHistoryRole.rider,
      );
    },
    act: (cubit) => cubit.watch('rider-1'),
    expect: () => const [
      RideHistoryState.loading(),
      RideHistoryState.loaded([sampleRide]),
    ],
  );

  blocTest<RideHistoryCubit, RideHistoryState>(
    'emits failure on stream error and supports retry',
    build: () {
      var calls = 0;
      when(
        () => repository.watchCompletedRides(
          uid: 'driver-1',
          role: RideHistoryRole.driver,
          limit: 25,
        ),
      ).thenAnswer((_) {
        calls++;
        if (calls == 1) {
          return Stream<List<RideHistoryItem>>.error(StateError('Offline'));
        }
        return Stream.value(const [sampleRide]);
      });
      return RideHistoryCubit(
        repository: repository,
        role: RideHistoryRole.driver,
      );
    },
    act: (cubit) async {
      await cubit.watch('driver-1');
      await Future<void>.delayed(Duration.zero);
      await cubit.retry();
    },
    expect: () => const [
      RideHistoryState.loading(),
      RideHistoryState.failure(
        'Unable to load ride history. Please try again.',
      ),
      RideHistoryState.loading(),
      RideHistoryState.loaded([sampleRide]),
    ],
    verify: (_) {
      verify(
        () => repository.watchCompletedRides(
          uid: 'driver-1',
          role: RideHistoryRole.driver,
          limit: 25,
        ),
      ).called(2);
    },
  );

  test('ignores stale stream events after watch is called again', () async {
    final first = StreamController<List<RideHistoryItem>>();
    final second = StreamController<List<RideHistoryItem>>();
    addTearDown(() async {
      await first.close();
      await second.close();
    });

    var call = 0;
    when(
      () => repository.watchCompletedRides(
        uid: any(named: 'uid'),
        role: RideHistoryRole.rider,
        limit: 25,
      ),
    ).thenAnswer((_) => (++call == 1 ? first : second).stream);

    final cubit = RideHistoryCubit(
      repository: repository,
      role: RideHistoryRole.rider,
    );
    addTearDown(cubit.close);

    await cubit.watch('rider-1');
    await cubit.watch('rider-2');

    first.add(const [sampleRide]);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state, const RideHistoryState.loading());

    second.add(const []);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state, const RideHistoryState.loaded([]));
  });
}
