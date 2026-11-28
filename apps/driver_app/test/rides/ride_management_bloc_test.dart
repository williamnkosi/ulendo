import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/notifications/bloc/notification_hub_bloc.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/services/location_service.dart';
import 'package:driver_app/services/polyline_service.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';

class MockLocationService extends Mock implements LocationService {}

class MockNotifications extends Mock implements NotificationHubBloc {}

class MockPolylines extends Mock implements PolylineService {}

class MockRides extends Mock implements RideManagementService {}

void main() {
  late MockLocationService location;
  late MockNotifications notifications;
  late MockPolylines polylines;
  late MockRides rides;

  setUp(() {
    location = MockLocationService();
    notifications = MockNotifications();
    polylines = MockPolylines();
    rides = MockRides();
    when(() => location.dispose()).thenAnswer((_) async {});
    when(() => notifications.stream).thenAnswer((_) => const Stream.empty());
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
    notificationHubBloc: notifications,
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
