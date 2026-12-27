import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    show Prediction;
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/home/ride_locations_cubit.dart';
import 'package:ulendo_models/ulendo_models.dart';

class _MockRepository extends Mock implements RideLocationRepository {}

void main() {
  const pickupLocation = Location(lat: -15, lng: 28, address: 'Pickup');
  const dropoffLocation = Location(lat: -16, lng: 29, address: 'Dropoff');
  const gpsPickupLocation = Location(
    lat: -13.9626,
    lng: 33.7741,
    address: 'Kamuzu Procession Rd, Lilongwe',
  );
  late _MockRepository repository;
  late Prediction pickup;
  late Prediction dropoff;

  setUp(() {
    repository = _MockRepository();
    pickup = Prediction(description: 'Pickup', placeId: 'pickup');
    dropoff = Prediction(description: 'Dropoff', placeId: 'dropoff');
    when(() => repository.resolve(pickup)).thenReturn(pickupLocation);
    when(() => repository.resolve(dropoff)).thenReturn(dropoffLocation);
    when(() => repository.resolveCurrentLocation())
        .thenAnswer((_) async => gpsPickupLocation);
  });

  RideLocationsCubit build({Location? initialPickup}) =>
      RideLocationsCubit(repository: repository, initialPickup: initialPickup);

  test('starts initial', () async {
    final cubit = build();
    expect(cubit.state, const RideLocationsState.initial());
    await cubit.close();
  });

  test('starts pickupLocated when given a valid initialPickup', () async {
    final cubit = build(initialPickup: gpsPickupLocation);
    expect(
      cubit.state,
      const RideLocationsState.pickupLocated(pickup: gpsPickupLocation),
    );
    expect(cubit.request, isNull);
    cubit.selected(RideLocationField.dropoff, dropoff);
    cubit.resolved(RideLocationField.dropoff, dropoff);
    expect(
      cubit.state,
      const RideLocationsState.ready(
        pickup: gpsPickupLocation,
        dropoff: dropoffLocation,
      ),
    );
    await cubit.close();
  });

  blocTest<RideLocationsCubit, RideLocationsState>(
    'both selections stay pending until both lookups resolve',
    build: build,
    act: (cubit) {
      cubit.selected(RideLocationField.pickup, pickup);
      cubit.selected(RideLocationField.dropoff, dropoff);
      cubit.resolved(RideLocationField.pickup, pickup);
      expect(cubit.state, const RideLocationsState.pending());
      cubit.resolved(RideLocationField.dropoff, dropoff);
    },
    expect: () => [
      const RideLocationsState.pending(),
      const RideLocationsState.ready(
        pickup: pickupLocation,
        dropoff: dropoffLocation,
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'invalid coordinates or conversion failure produces user-safe failure',
    build: build,
    setUp: () =>
        when(() => repository.resolve(pickup))
            .thenThrow(const FormatException('secret details')),
    act: (cubit) {
      cubit.selected(RideLocationField.pickup, pickup);
      cubit.resolved(RideLocationField.pickup, pickup);
    },
    expect: () => [
      const RideLocationsState.pending(),
      const RideLocationsState.failure(
        'Could not resolve this location. Please select it again.',
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'lookup failure invalidates pending response',
    build: build,
    act: (cubit) {
      cubit.selected(RideLocationField.pickup, pickup);
      cubit.lookupFailed(RideLocationField.pickup);
      cubit.resolved(RideLocationField.pickup, pickup);
    },
    expect: () => [
      const RideLocationsState.pending(),
      const RideLocationsState.failure(
        'Location lookup failed. Please select the location again.',
      ),
    ],
    verify: (_) => verifyNever(() => repository.resolve(pickup)),
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'older response for same place cannot replace newer selection',
    build: build,
    act: (cubit) {
      final newer = Prediction(description: 'Pickup', placeId: 'pickup');
      when(() => repository.resolve(newer)).thenReturn(pickupLocation);
      cubit.selected(RideLocationField.pickup, pickup);
      cubit.selected(RideLocationField.pickup, newer);
      cubit.resolved(RideLocationField.pickup, pickup);
      cubit.resolved(RideLocationField.pickup, newer);
    },
    expect: () => [const RideLocationsState.pending()],
    verify: (_) => verifyNever(() => repository.resolve(pickup)),
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'editing ready selection invalidates readiness and rejects its late callback',
    build: build,
    act: (cubit) {
      cubit.selected(RideLocationField.pickup, pickup);
      cubit.selected(RideLocationField.dropoff, dropoff);
      cubit.resolved(RideLocationField.pickup, pickup);
      cubit.resolved(RideLocationField.dropoff, dropoff);
      cubit.textChanged(RideLocationField.pickup, 'New text');
      cubit.textChanged(RideLocationField.pickup, 'Pickup');
      cubit.resolved(RideLocationField.pickup, pickup);
    },
    expect: () => [
      const RideLocationsState.pending(),
      const RideLocationsState.ready(
        pickup: pickupLocation,
        dropoff: dropoffLocation,
      ),
      const RideLocationsState.pending(),
    ],
    verify: (_) => verify(() => repository.resolve(pickup)).called(1),
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'useCurrentLocation populates pickup and becomes ready once dropoff resolves',
    build: build,
    act: (cubit) async {
      await cubit.useCurrentLocation();
      // Syncing the text controller with the GPS address preserves pickup.
      cubit.textChanged(RideLocationField.pickup, gpsPickupLocation.address);
      cubit.selected(RideLocationField.dropoff, dropoff);
      cubit.resolved(RideLocationField.dropoff, dropoff);
    },
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.pickupLocated(pickup: gpsPickupLocation),
      const RideLocationsState.pending(),
      const RideLocationsState.ready(
        pickup: gpsPickupLocation,
        dropoff: dropoffLocation,
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'useCurrentLocation emits ready immediately when dropoff is already resolved',
    build: build,
    act: (cubit) async {
      cubit.selected(RideLocationField.dropoff, dropoff);
      cubit.resolved(RideLocationField.dropoff, dropoff);
      await cubit.useCurrentLocation();
    },
    expect: () => [
      const RideLocationsState.pending(),
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.ready(
        pickup: gpsPickupLocation,
        dropoff: dropoffLocation,
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'editing GPS pickup text revokes readiness',
    build: build,
    act: (cubit) async {
      await cubit.useCurrentLocation();
      cubit.selected(RideLocationField.dropoff, dropoff);
      cubit.resolved(RideLocationField.dropoff, dropoff);
      cubit.textChanged(RideLocationField.pickup, 'Edited GPS address');
    },
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.pickupLocated(pickup: gpsPickupLocation),
      const RideLocationsState.pending(),
      const RideLocationsState.ready(
        pickup: gpsPickupLocation,
        dropoff: dropoffLocation,
      ),
      const RideLocationsState.pending(),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'manual pickup edit while GPS is in flight discards stale GPS result',
    build: build,
    setUp: () {},
    act: (cubit) async {
      final completer = Completer<Location>();
      when(() => repository.resolveCurrentLocation())
          .thenAnswer((_) => completer.future);
      final future = cubit.useCurrentLocation();
      cubit.textChanged(RideLocationField.pickup, 'Manual entry');
      completer.complete(gpsPickupLocation);
      await future;
    },
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.pending(),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'rapid duplicate GPS lookups apply only the newest completion',
    build: build,
    act: (cubit) async {
      final first = Completer<Location>();
      final second = Completer<Location>();
      const newerGps = Location(
        lat: -13.97,
        lng: 33.78,
        address: 'Area 3, Lilongwe',
      );
      var calls = 0;
      when(() => repository.resolveCurrentLocation()).thenAnswer((_) {
        calls++;
        return calls == 1 ? first.future : second.future;
      });
      final f1 = cubit.useCurrentLocation();
      final f2 = cubit.useCurrentLocation();
      second.complete(newerGps);
      await f2;
      first.complete(gpsPickupLocation);
      await f1;
    },
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.pickupLocated(
        pickup: Location(lat: -13.97, lng: 33.78, address: 'Area 3, Lilongwe'),
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'surfaces RiderLocationException message on GPS failure',
    build: build,
    setUp: () => when(() => repository.resolveCurrentLocation()).thenThrow(
      const RiderLocationException(
        RiderLocationFailureReason.permissionDenied,
        'Location permission is off. Enable location access or enter your pickup manually.',
      ),
    ),
    act: (cubit) => cubit.useCurrentLocation(),
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.failure(
        'Location permission is off. Enable location access or enter your pickup manually.',
      ),
    ],
  );

  blocTest<RideLocationsCubit, RideLocationsState>(
    'maps unexpected GPS errors to user-safe failure message',
    build: build,
    setUp: () =>
        when(() => repository.resolveCurrentLocation())
            .thenThrow(StateError('internal native detail')),
    act: (cubit) => cubit.useCurrentLocation(),
    expect: () => [
      const RideLocationsState.locatingPickup(),
      const RideLocationsState.failure(
        'Unable to get your current location. Please try again or enter it manually.',
      ),
    ],
  );

  test('closed cubit ignores callbacks and in-flight GPS completion', () async {
    final completer = Completer<Location>();
    when(() => repository.resolveCurrentLocation())
        .thenAnswer((_) => completer.future);
    final cubit = build();
    final future = cubit.useCurrentLocation();
    cubit.selected(RideLocationField.pickup, pickup);
    await cubit.close();
    completer.complete(gpsPickupLocation);
    await future;
    cubit.resolved(RideLocationField.pickup, pickup);
    cubit.textChanged(RideLocationField.pickup, 'changed');
    cubit.lookupFailed(RideLocationField.pickup);
    cubit.selected(RideLocationField.dropoff, dropoff);
    verifyNever(() => repository.resolve(pickup));
  });
}
