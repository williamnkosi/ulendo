import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/services/location_service.dart';
import 'package:driver_app/services/polyline_service.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';
import 'package:ulendo_models/models/location_data.dart';

class MockLocationService extends Mock implements LocationService {}

class MockPolylines extends Mock implements PolylineService {}

class MockRides extends Mock implements RideManagementService {}

void main() {
  late MockLocationService location;
  late MockPolylines polylines;
  late MockRides rides;

  setUp(() {
    location = MockLocationService();
    polylines = MockPolylines();
    rides = MockRides();
    when(() => rides.watchRideOffers()).thenAnswer((_) => const Stream.empty());
    when(() => location.isStreaming()).thenReturn(true);
    when(() => location.dispose()).thenAnswer((_) async {});
    when(() => location.currentLocation).thenReturn(
      const LocationData(driverId: 'driver-123', latitude: 1, longitude: 2),
    );
    when(
      () => location.startLocationStreaming(
        updateInterval: any(named: 'updateInterval'),
      ),
    ).thenAnswer((_) async {});
    when(() => location.stopLocationStreaming()).thenAnswer((_) async {});
    when(() => location.listenToLocationUpdates())
        .thenAnswer((_) => const Stream.empty());
    when(() => rides.goOnline()).thenAnswer((_) async {});
    when(() => rides.goOffline()).thenAnswer((_) async {});
    when(() => rides.getRideDetails('ride-123')).thenAnswer(
      (_) async => {
        'rideId': 'ride-123',
        'pickup': {'latitude': 1, 'longitude': 2, 'address': 'Pickup'},
        'dropoff': {'latitude': 3, 'longitude': 4, 'address': 'Dropoff'},
      },
    );
    when(() => rides.acceptRide(any())).thenAnswer((_) async {});
    when(() => rides.arriveAtPickup(any())).thenAnswer((_) async {});
    when(() => rides.startRide(any())).thenAnswer((_) async {});
    when(() => rides.completeRide(any())).thenAnswer((_) async {});
    when(
      () => polylines.getPolylines(
        pickupLat: any(named: 'pickupLat'),
        pickupLng: any(named: 'pickupLng'),
        dropoffLat: any(named: 'dropoffLat'),
        dropoffLng: any(named: 'dropoffLng'),
      ),
    ).thenAnswer((_) async => {});
  });

  RideManagementBloc buildBloc() => RideManagementBloc(
    locationService: location,
    polylineService: polylines,
    rideManagementService: rides,
  );

  Future<void> send(
    RideManagementBloc bloc,
    RideManagementEvent event,
    bool Function(RideManagementState) matches,
  ) async {
    final done = bloc.stream.firstWhere(matches);
    bloc.add(event);
    await done;
  }

  Future<void> offer(RideManagementBloc bloc) => send(
    bloc,
    const RideOfferReceivedEvent(
      notification: RideNotificationMessage(rideId: 'ride-123'),
    ),
    (state) => state is RideOffered,
  );

  test('initial state is offline', () async {
    final bloc = buildBloc();
    expect(bloc.state, isA<Offline>());
    await bloc.close();
  });

  test(
    'assignment stream shows an existing offer and starts its GPS tracking',
    () async {
      final assignments = StreamController<RideNotificationMessage>();
      when(() => rides.watchRideOffers()).thenAnswer((_) => assignments.stream);
      when(() => location.isStreaming()).thenReturn(false);
      final bloc = buildBloc();
      final offered = bloc.stream.firstWhere((s) => s is RideOffered);
      assignments.add(const RideNotificationMessage(rideId: 'ride-123'));
      final state = await offered as RideOffered;
      expect(state.notification.rideId, 'ride-123');
      expect(state.currentLocation.latitude, 1);
      expect(bloc.isOnline, isTrue);
      verify(
        () => location.startLocationStreaming(
          updateInterval: const Duration(seconds: 10),
        ),
      ).called(1);
      await bloc.close();
      expect(assignments.hasListener, isFalse);
      await assignments.close();
    },
  );

  blocTest<RideManagementBloc, RideManagementState>(
    'publishes location before going online and goes offline before stopping',
    build: buildBloc,
    act: (bloc) async {
      await send(bloc, const GoOnlineEvent(), (s) => s is Online);
      expect(bloc.isOnline, isTrue);
      await send(bloc, const GoOfflineEvent(), (s) => s is Offline);
      expect(bloc.isOnline, isFalse);
    },
    expect: () => [
      isA<Online>().having(
        (s) => s.currentLocation?.latitude,
        'initial GPS fix without a database stream event',
        1,
      ),
      isA<Offline>(),
    ],
    verify: (_) => verifyInOrder([
      () => location.startLocationStreaming(
        updateInterval: const Duration(seconds: 10),
      ),
      () => rides.goOnline(),
      () => rides.goOffline(),
      () => location.stopLocationStreaming(),
    ]),
  );

  blocTest<RideManagementBloc, RideManagementState>(
    'failed online request stops tracking and stays unavailable',
    build: () {
      when(() => rides.goOnline()).thenAnswer(
        (_) async => throw RideManagementException('Driver account required'),
      );
      return buildBloc();
    },
    act: (bloc) async {
      await send(bloc, const GoOnlineEvent(), (s) => s is RideManagementError);
      expect(bloc.isOnline, isFalse);
    },
    expect: () => [isA<RideManagementError>()],
    verify: (_) => verify(() => location.stopLocationStreaming()).called(1),
  );

  blocTest<RideManagementBloc, RideManagementState>(
    'failed initial location never calls the online function',
    build: () {
      when(
        () => location.startLocationStreaming(
          updateInterval: any(named: 'updateInterval'),
        ),
      ).thenAnswer((_) async => throw LocationServiceException('GPS failed'));
      return buildBloc();
    },
    act: (bloc) =>
        send(bloc, const GoOnlineEvent(), (s) => s is RideManagementError),
    expect: () => [isA<RideManagementError>()],
    verify: (_) => verifyNever(() => rides.goOnline()),
  );

  blocTest<RideManagementBloc, RideManagementState>(
    'missing initial fix reports an error instead of Online with null location',
    build: () {
      when(() => location.currentLocation).thenReturn(null);
      return buildBloc();
    },
    act: (bloc) =>
        send(bloc, const GoOnlineEvent(), (s) => s is RideManagementError),
    expect: () => [isA<RideManagementError>()],
    verify: (_) {
      verifyNever(() => rides.goOnline());
      verify(() => location.stopLocationStreaming()).called(1);
    },
  );

  blocTest<RideManagementBloc, RideManagementState>(
    'rejected offline request retains online state and tracking',
    build: () {
      when(
        () => rides.goOffline(),
      ).thenAnswer((_) async => throw RideManagementException('Ride active'));
      return buildBloc();
    },
    act: (bloc) async {
      await send(bloc, const GoOnlineEvent(), (s) => s is Online);
      await send(bloc, const GoOfflineEvent(), (s) => s is RideManagementError);
      expect(bloc.isOnline, isTrue);
    },
    expect: () => [isA<Online>(), isA<RideManagementError>()],
    verify: (_) => verifyNever(() => location.stopLocationStreaming()),
  );

  test('waits for online acknowledgement and ignores duplicate taps', () async {
    final entered = Completer<void>();
    final acknowledged = Completer<void>();
    when(() => rides.goOnline()).thenAnswer((_) {
      entered.complete();
      return acknowledged.future;
    });
    final bloc = buildBloc();
    final online = bloc.stream.firstWhere((s) => s is Online);
    bloc.add(const GoOnlineEvent());
    await entered.future;
    expect(bloc.isOnline, isFalse);
    expect(bloc.state, isA<Offline>());
    bloc.add(const GoOnlineEvent());
    await Future<void>.delayed(Duration.zero);
    acknowledged.complete();
    await online;
    verify(() => rides.goOnline()).called(1);
    await bloc.close();
  });

  blocTest<RideManagementBloc, RideManagementState>(
    'calls every lifecycle command in order using the offered ride ID',
    build: buildBloc,
    act: (bloc) async {
      await offer(bloc);
      await send(bloc, const AcceptRideEvent(), (s) => s is EnRouteToPickup);
      await send(bloc, const ArrivedAtPickupEvent(), (s) => s is Waiting);
      await send(
        bloc,
        const PassengerPickedUpEvent(),
        (s) => s is EnRouteToDestination,
      );
      await send(bloc, const CompleteRideEvent(), (s) => s is RideCompleted);
    },
    expect: () => [
      isA<RideOffered>().having(
        (s) => s.notification.pickupLat,
        'new coordinate field',
        1,
      ),
      isA<RideAcceptanceLoading>(),
      isA<EnRouteToPickup>(),
      isA<Waiting>(),
      isA<EnRouteToDestination>(),
      isA<RideCompleted>(),
    ],
    verify: (_) {
      verifyInOrder([
        () => rides.acceptRide('ride-123'),
        () => rides.arriveAtPickup('ride-123'),
        () => rides.startRide('ride-123'),
        () => rides.completeRide('ride-123'),
      ]);
    },
  );

  for (final failure in ['accept', 'arrive', 'start', 'complete']) {
    blocTest<RideManagementBloc, RideManagementState>(
      'does not advance when $failure fails',
      build: () {
        Future<void> fail() async =>
            throw RideManagementException('Command rejected');
        switch (failure) {
          case 'accept':
            when(() => rides.acceptRide(any())).thenAnswer((_) => fail());
          case 'arrive':
            when(() => rides.arriveAtPickup(any())).thenAnswer((_) => fail());
          case 'start':
            when(() => rides.startRide(any())).thenAnswer((_) => fail());
          case 'complete':
            when(() => rides.completeRide(any())).thenAnswer((_) => fail());
        }
        return buildBloc();
      },
      act: (bloc) async {
        await offer(bloc);
        await send(
          bloc,
          const AcceptRideEvent(),
          (s) => s is EnRouteToPickup || s is RideManagementError,
        );
        if (failure == 'accept') return;
        await send(
          bloc,
          const ArrivedAtPickupEvent(),
          (s) => s is Waiting || s is RideManagementError,
        );
        if (failure == 'arrive') return;
        await send(
          bloc,
          const PassengerPickedUpEvent(),
          (s) => s is EnRouteToDestination || s is RideManagementError,
        );
        if (failure == 'start') return;
        await send(
          bloc,
          const CompleteRideEvent(),
          (s) => s is RideManagementError,
        );
      },
      expect: () => [
        isA<RideOffered>(),
        isA<RideAcceptanceLoading>(),
        if (failure != 'accept') isA<EnRouteToPickup>(),
        if (failure == 'start' || failure == 'complete') isA<Waiting>(),
        if (failure == 'complete') isA<EnRouteToDestination>(),
        isA<RideManagementError>(),
      ],
    );
  }
}
