import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:mocktail/mocktail.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/rider_shell/rider_shell.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';

class _FakeMaps extends maps.GoogleMapsFlutterPlatform {
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) => const SizedBox();
}

class _MockTrips extends Mock implements TripManagementRepository {}

class _MockUsers extends Mock implements UserDataRepository {}

class _MockHistory extends Mock implements RideHistoryRepository {}

class _MockLocations extends Mock implements RideLocationRepository {}

class _GrantedPermissions implements PermissionsService {
  @override
  Future<PermissionStatus> getPermissionStatus(
    RideSharingPermission permission,
  ) async => PermissionStatus.granted;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const riderProfile = UserModel(
    uid: 'rider-1',
    firstName: 'Ada',
    lastName: 'Lovelace',
    email: 'ada@example.com',
    phoneNumber: '+265999000111',
  );
  const activeTrip = ActiveTrip(
    rideId: 'ride-42',
    riderId: 'rider-1',
    driverId: 'driver-7',
    status: RideStatus.arrived,
    pickup: Location(lat: -13.96, lng: 33.77, address: 'City Centre'),
    dropoff: Location(lat: -13.98, lng: 33.79, address: 'Gateway Mall'),
    driverDetails: DriverDetails(
      driverId: 'driver-7',
      name: 'Jane Banda',
      vehicleMake: 'Toyota',
      vehicleModel: 'Corolla',
      vehicleColor: 'Silver',
      plate: 'ABC 123',
    ),
  );
  const completedTrip = ActiveTrip(
    rideId: 'ride-done',
    riderId: 'rider-1',
    driverId: 'driver-7',
    status: RideStatus.completed,
    pickup: Location(lat: -13.96, lng: 33.77, address: 'City Centre'),
    dropoff: Location(lat: -13.98, lng: 33.79, address: 'Gateway Mall'),
  );

  late StreamController<RemoteMessage> foreground;
  late StreamController<RemoteMessage> opened;
  late StreamController<String?> activeRideId;
  late _MockTrips trips;
  late _MockUsers users;
  late _MockHistory history;
  late _MockLocations locations;

  setUp(() {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = _FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
    dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
    addTearDown(dotenv.clean);

    foreground = StreamController<RemoteMessage>.broadcast();
    opened = StreamController<RemoteMessage>.broadcast();
    activeRideId = StreamController<String?>.broadcast();
    trips = _MockTrips();
    users = _MockUsers();
    history = _MockHistory();
    locations = _MockLocations();

    when(() => users.getUser('rider-1')).thenAnswer((_) async => riderProfile);
    when(() => users.watchUser('rider-1'))
        .thenAnswer((_) => Stream.value(riderProfile));
    when(
      () => history.watchCompletedRides(
        uid: 'rider-1',
        role: RideHistoryRole.rider,
      ),
    ).thenAnswer((_) => Stream.value(const []));
    when(() => locations.resolveCurrentLocation()).thenAnswer(
      (_) async =>
          const Location(lat: -13.96, lng: 33.77, address: 'City Centre'),
    );
    when(() => locations.watchCoordinates())
        .thenAnswer((_) => const Stream.empty());
    when(() => trips.watchActiveRideId())
        .thenAnswer((_) => activeRideId.stream);
    when(() => trips.watchTrip(rideId: 'ride-42'))
        .thenAnswer((_) => Stream.value(activeTrip));
    when(() => trips.getTrip(rideId: 'ride-42'))
        .thenAnswer((_) async => activeTrip);
    when(() => trips.getTrip(rideId: 'ride-done'))
        .thenThrow(const FormatException('not active'));
    when(() => trips.getCompletedTrip(rideId: 'ride-done'))
        .thenAnswer((_) async => completedTrip);

    addTearDown(() async {
      await foreground.close();
      await opened.close();
      await activeRideId.close();
    });
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    Future<RemoteMessage?> Function()? initialMessage,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RiderShell(
          userId: 'rider-1',
          email: 'ada@example.com',
          fcmService: FCMService(
            foreground: foreground.stream,
            opened: opened.stream,
            initialMessage: initialMessage ?? () async => null,
          ),
          currentUid: () => 'rider-1',
          userDataRepository: users,
          rideHistoryRepository: history,
          locationRepository: locations,
          tripManagementRepository: trips,
          permissionsService: _GrantedPermissions(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'background notification tap switches from Activity tab directly to active trip view',
    (tester) async {
      await pumpShell(tester);

      // Navigate to the Activity tab before tapping the background alert.
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Current ride'), findsOneWidget);

      // Simulate tapping a background FCM notification.
      opened.add(
        const RemoteMessage(
          data: {
            'type': 'ride_status',
            'rideId': 'ride-42',
            'status': 'arrived',
          },
          notification: RemoteNotification(
            title: 'Driver has arrived',
            body: 'Jane Banda is waiting at your pickup location.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Ride'), findsOneWidget);
      expect(find.text('Driver has arrived'), findsOneWidget);
      expect(find.text('Jane Banda'), findsOneWidget);
    },
  );

  testWidgets(
    'foreground notification banner tap routes from Activity tab to active trip view',
    (tester) async {
      await pumpShell(tester);

      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Current ride'), findsOneWidget);

      foreground.add(
        const RemoteMessage(
          data: {
            'type': 'ride_status',
            'rideId': 'ride-42',
            'status': 'arrived',
          },
          notification: RemoteNotification(
            title: 'Driver has arrived',
            body: 'Jane Banda is waiting at your pickup location.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('rider_notification_banner')),
        findsOneWidget,
      );
      expect(find.text('Driver has arrived'), findsOneWidget);

      await tester.tap(find.byKey(const Key('rider_notification_banner')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rider_notification_banner')), findsNothing);
      expect(find.text('Your Ride'), findsOneWidget);
      expect(find.text('Driver has arrived'), findsOneWidget);
      expect(find.text('Jane Banda'), findsOneWidget);
    },
  );

  testWidgets(
    'background notification tap pops pushed sub-routes and opens active trip view',
    (tester) async {
      await pumpShell(tester);

      // Push RideRequestPage on top of HomePage.
      await tester.tap(find.text('Request a Ride'));
      await tester.pumpAndSettle();
      expect(find.text('Pickup Location'), findsOneWidget);

      opened.add(
        const RemoteMessage(
          data: {
            'type': 'ride_status',
            'rideId': 'ride-42',
            'status': 'arrived',
          },
          notification: RemoteNotification(
            title: 'Driver has arrived',
            body: 'Jane Banda is waiting at your pickup location.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pickup Location'), findsNothing);
      expect(find.text('Your Ride'), findsOneWidget);
      expect(find.text('Driver has arrived'), findsOneWidget);
    },
  );

  testWidgets(
    'cold-start initialMessage loads completed trip outcome when pointer is already cleared',
    (tester) async {
      await pumpShell(
        tester,
        initialMessage: () async => const RemoteMessage(
          data: {
            'type': 'ride_status',
            'rideId': 'ride-done',
            'status': 'completed',
          },
          notification: RemoteNotification(
            title: 'Ride completed',
            body: 'Thanks for riding with Ulendo.',
          ),
        ),
      );

      expect(find.text('Your Ride'), findsOneWidget);
      expect(find.text('Ride completed'), findsOneWidget);
      expect(find.text('Back to Home'), findsOneWidget);
    },
  );

  test('TripManagementBloc ignores stale/missing notification ride without stranding rider', () async {
    when(() => trips.getTrip(rideId: 'missing-ride'))
        .thenThrow(const FormatException('not found'));
    when(() => trips.getCompletedTrip(rideId: 'missing-ride'))
        .thenThrow(const FormatException('not found'));

    final bloc = TripManagementBloc(repository: trips);
    addTearDown(bloc.close);

    bloc.add(const FocusRideFromNotificationEvent('missing-ride'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bloc.state, const TripInitial());
  });
}
