import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/home/rider_home_map_cubit.dart';
import 'package:ulendo_models/ulendo_models.dart';

class _MockLocationRepository extends Mock implements RideLocationRepository {}

void main() {
  const initialLocation = Location(
    lat: -13.9626,
    lng: 33.7741,
    address: 'Kamuzu Procession Rd, Lilongwe',
  );
  const refreshedLocation = Location(
    lat: -13.9700,
    lng: 33.7800,
    address: 'City Centre, Lilongwe',
  );

  late _MockLocationRepository repository;
  late StreamController<RiderCoordinates> coordsController;

  setUp(() {
    repository = _MockLocationRepository();
    coordsController = StreamController<RiderCoordinates>.broadcast();
    when(() => repository.resolveCurrentLocation())
        .thenAnswer((_) async => initialLocation);
    when(() => repository.watchCoordinates())
        .thenAnswer((_) => coordsController.stream);
    when(() => repository.resolveAddress(any(), any()))
        .thenAnswer((_) async => 'Updated Rd, Lilongwe');
  });

  tearDown(() async {
    await coordsController.close();
  });

  RiderHomeMapCubit build() => RiderHomeMapCubit(repository: repository);

  test('starts initial with null currentLocation', () async {
    final cubit = build();
    expect(cubit.state, const RiderHomeMapState.initial());
    expect(cubit.currentLocation, isNull);
    await cubit.close();
  });

  blocTest<RiderHomeMapCubit, RiderHomeMapState>(
    'loads current location and updates live from coordinate stream',
    build: build,
    act: (cubit) async {
      await cubit.loadCurrentLocation();
      coordsController.add((lat: -13.9650, lng: 33.7760));
      await Future<void>.delayed(Duration.zero);
    },
    expect: () => [
      const RiderHomeMapState.loading(),
      const RiderHomeMapState.located(location: initialLocation),
      const RiderHomeMapState.located(
        location: Location(
          lat: -13.9650,
          lng: 33.7760,
          address: 'Kamuzu Procession Rd, Lilongwe',
        ),
      ),
      const RiderHomeMapState.located(
        location: Location(
          lat: -13.9650,
          lng: 33.7760,
          address: 'Updated Rd, Lilongwe',
        ),
      ),
    ],
  );

  blocTest<RiderHomeMapCubit, RiderHomeMapState>(
    'reloading while already located refreshes without flashing loading',
    build: build,
    act: (cubit) async {
      await cubit.loadCurrentLocation();
      when(() => repository.resolveCurrentLocation())
          .thenAnswer((_) async => refreshedLocation);
      await cubit.loadCurrentLocation();
    },
    expect: () => [
      const RiderHomeMapState.loading(),
      const RiderHomeMapState.located(location: initialLocation),
      const RiderHomeMapState.located(location: refreshedLocation),
    ],
  );

  blocTest<RiderHomeMapCubit, RiderHomeMapState>(
    'emits unavailable with RiderLocationException details',
    build: build,
    setUp: () => when(() => repository.resolveCurrentLocation()).thenThrow(
      const RiderLocationException(
        RiderLocationFailureReason.serviceDisabled,
        'Location services are off. Turn on GPS or enter your pickup manually.',
      ),
    ),
    act: (cubit) => cubit.loadCurrentLocation(),
    expect: () => [
      const RiderHomeMapState.loading(),
      const RiderHomeMapState.unavailable(
        reason: RiderLocationFailureReason.serviceDisabled,
        message: 'Location services are off. Turn on GPS or enter your pickup manually.',
      ),
    ],
  );

  blocTest<RiderHomeMapCubit, RiderHomeMapState>(
    'maps unexpected errors to user-safe unavailable state',
    build: build,
    setUp: () =>
        when(() => repository.resolveCurrentLocation())
            .thenThrow(Exception('secret platform error')),
    act: (cubit) => cubit.loadCurrentLocation(),
    expect: () => [
      const RiderHomeMapState.loading(),
      const RiderHomeMapState.unavailable(
        reason: RiderLocationFailureReason.unavailable,
        message: 'Unable to determine your location. You can still enter your pickup manually.',
      ),
    ],
  );

  blocTest<RiderHomeMapCubit, RiderHomeMapState>(
    'ignores stale earlier loadCurrentLocation completion',
    build: build,
    act: (cubit) async {
      final first = Completer<Location>();
      final second = Completer<Location>();
      var calls = 0;
      when(() => repository.resolveCurrentLocation()).thenAnswer((_) {
        calls++;
        return calls == 1 ? first.future : second.future;
      });
      final f1 = cubit.loadCurrentLocation();
      final f2 = cubit.loadCurrentLocation();
      second.complete(refreshedLocation);
      await f2;
      first.complete(initialLocation);
      await f1;
    },
    expect: () => [
      const RiderHomeMapState.loading(),
      const RiderHomeMapState.located(location: refreshedLocation),
    ],
  );

  test('cancels stream and ignores in-flight updates after close', () async {
    final completer = Completer<Location>();
    when(() => repository.resolveCurrentLocation())
        .thenAnswer((_) => completer.future);
    final cubit = build();
    final future = cubit.loadCurrentLocation();
    await cubit.close();
    completer.complete(initialLocation);
    await future;
    expect(coordsController.hasListener, isFalse);
  });
}
