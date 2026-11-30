import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/home/home_page.dart';
import 'package:driver_app/home/driver_gps_cubit.dart';
import 'package:driver_app/notifications/bloc/notification_hub_bloc.dart';
import 'package:driver_app/home/widgets/generic_route_map.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/home/widgets/waiting_screen.dart';
import 'package:driver_app/rides/ride_details_page.dart';
import 'package:ulendo_models/models/ride_request.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';
import 'package:driver_app/rides/widgets/driver_recovery_panel.dart';

class MockRides extends MockBloc<RideManagementEvent, RideManagementState>
    implements RideManagementBloc {}

class MockPermissions extends MockBloc<PermissionsEvent, PermissionsState>
    implements PermissionsBloc {}

class MockAlerts extends MockBloc<NotificationHubEvent, NotificationHubState>
    implements NotificationHubBloc {}

class MockGps extends MockCubit<DriverGpsState> implements DriverGpsCubit {}

void main() {
  late MockRides rides;
  late MockPermissions permissions;
  late MockAlerts alerts;
  late MockGps gps;

  setUpAll(() {
    registerFallbackValue(const RetrySyncEvent());
    registerFallbackValue(const CheckDriverPermissionsEvent());
  });
  setUp(() {
    rides = MockRides();
    final warning = ValueNotifier<String?>(null);
    when(() => rides.trackingWarning).thenReturn(warning);
    addTearDown(warning.dispose);
    permissions = MockPermissions();
    alerts = MockAlerts();
    gps = MockGps();
    whenListen(
      gps,
      const Stream<DriverGpsState>.empty(),
      initialState: const DriverGpsAvailable(),
    );
    whenListen(
      alerts,
      const Stream<NotificationHubState>.empty(),
      initialState: const FCMReady(fcmToken: 'test-token'),
    );
    when(() => rides.isOnline).thenReturn(false);
    when(() => rides.canChangeAvailability).thenReturn(false);
    whenListen(
      permissions,
      const Stream<PermissionsState>.empty(),
      initialState: const PermissionsDriverGranted(),
    );
  });

  Future<void> home(
    WidgetTester tester,
    RideManagementState state, {
    Stream<RideManagementState> states = const Stream.empty(),
  }) async {
    whenListen(rides, states, initialState: state);
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RideManagementBloc>.value(value: rides),
            BlocProvider<PermissionsBloc>.value(value: permissions),
            BlocProvider<NotificationHubBloc>.value(value: alerts),
            BlocProvider<DriverGpsCubit>.value(value: gps),
          ],
          child: const DriverHomePage(),
        ),
      ),
    );
  }

  testWidgets('recovery warnings keep content visible and recheck on resume', (
    tester,
  ) async {
    final states = StreamController<PermissionsState>();
    whenListen(
      permissions,
      states.stream,
      initialState: const PermissionsSuccess(
        grantedPermissions: [],
        deniedPermissions: [RideSharingPermission.fineLocation],
      ),
    );
    when(() => rides.isOnline).thenReturn(true);
    rides.trackingWarning.value = 'GPS is off.';
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RideManagementBloc>.value(value: rides),
            BlocProvider<PermissionsBloc>.value(value: permissions),
          ],
          child: const Scaffold(
            body: Column(
              children: [DriverRecoveryPanel(), Text('Trip controls')],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Trip controls'), findsOneWidget);
    expect(find.text('GPS is off.'), findsOneWidget);
    await tester.tap(find.text('App settings').first);
    verify(() => permissions.add(const OpenAppSettingsEvent())).called(1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    verify(() => permissions.add(const CheckDriverPermissionsEvent()))
        .called(1);
    verify(() => rides.add(const RetryTrackingEvent())).called(1);
    rides.trackingWarning.value = null;
    states.add(const PermissionsDriverGranted());
    await tester.pump();
    expect(find.text('GPS is off.'), findsNothing);
    expect(find.text('Retry permissions'), findsNothing);
    expect(find.text('Trip controls'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await states.close();
  });

  testWidgets('startup shows synchronization instead of an offline screen', (
    tester,
  ) async {
    await home(tester, const Synchronizing());
    expect(find.text('Synchronizing your trip…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets(
    'waiting screen and boarding control survive loading and inline failure',
    (tester) async {
      final states = StreamController<RideManagementState>();
      const waiting = Waiting(
        rideId: 'ride-123',
        rideRequest: RideRequest(
          pickup: Location(lat: 1, lng: 2, address: 'Pickup address'),
          dropoff: Location(lat: 3, lng: 4, address: 'Destination address'),
        ),
      );
      await home(tester, waiting, states: states.stream);
      final screen = tester.element(find.byType(WaitingScreen));
      states.add(
        waiting.copyWith(
          action: const TripActionFeedback.submitting(RideCommand.start),
        ),
      );
      await tester.pump();
      expect(find.text('Starting ride…'), findsOneWidget);
      expect(find.text('Passenger Boarded ✓'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Passenger Boarded ✓'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.element(find.byType(WaitingScreen)), same(screen));
      states.add(
        waiting.copyWith(
          action: const TripActionFeedback.awaitingConfirmation(
            RideCommand.start,
          ),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Passenger Boarded ✓'),
            )
            .onPressed,
        isNull,
      );
      states.add(
        waiting.copyWith(
          action: const TripActionFeedback.failure(
            RideCommand.start,
            'Boarding update failed',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Boarding update failed'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Passenger Boarded ✓'),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text('Passenger Boarded ✓'), findsOneWidget);
      expect(find.text('Pickup address'), findsOneWidget);
      expect(find.text('Retry synchronization'), findsNothing);
      expect(tester.element(find.byType(WaitingScreen)), same(screen));
      await tester.tap(find.text('Dismiss'));
      verify(() => rides.add(const DismissActionFeedbackEvent())).called(1);
      states.add(waiting);
      await tester.pumpAndSettle();
      expect(find.text('Boarding update failed'), findsNothing);
      expect(find.text('Passenger Boarded ✓'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await states.close();
    },
  );

  testWidgets(
    'acceptance feedback keeps offer details and accept control rendered',
    (tester) async {
      final states = StreamController<RideManagementState>();
      const offered = RideOffered(
        notification: RideNotificationMessage(
          rideId: 'ride-123',
          pickupAddress: 'Pickup address',
          dropoffAddress: 'Destination address',
        ),
      );
      whenListen(rides, states.stream, initialState: offered);
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<RideManagementBloc>.value(value: rides),
              BlocProvider<PermissionsBloc>.value(value: permissions),
            ],
            child: const RideDetailsPage(),
          ),
        ),
      );
      states.add(
        offered.copyWith(
          action: const TripActionFeedback.submitting(RideCommand.accept),
        ),
      );
      await tester.pump();
      expect(find.text('Accepting ride…'), findsOneWidget);
      expect(find.text('Accept Ride'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Accept Ride'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Decline Ride'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
      states.add(
        offered.copyWith(
          action: const TripActionFeedback.failure(
            RideCommand.accept,
            'Offer update failed',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Offer update failed'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Accept Ride'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Decline Ride'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isTrue);
      expect(find.text('Accept Ride'), findsOneWidget);
      expect(find.text('Pickup address'), findsOneWidget);
      expect(find.text('No ride notification available'), findsNothing);
      await tester.ensureVisible(find.text('Decline Ride'));
      await tester.tap(find.text('Decline Ride'));
      verify(() => rides.add(const DeclineRideEvent())).called(1);
      await tester.pumpWidget(const SizedBox());
      await states.close();
    },
  );

  testWidgets('sync failure exposes retry and disables availability changes', (
    tester,
  ) async {
    await home(tester, const SyncFailure('Connection lost'));
    expect(find.text('Connection lost'), findsOneWidget);
    await tester.tap(find.text('Retry synchronization'));
    verify(() => rides.add(const RetrySyncEvent())).called(1);
    await tester.tap(find.byType(Tooltip));
    verifyNever(() => rides.add(const GoOnlineEvent()));
  });

  testWidgets('pickup and completion maps receive pending action protection', (
    tester,
  ) async {
    const request = RideRequest(
      pickup: Location(lat: 1, lng: 2, address: 'Pickup'),
      dropoff: Location(lat: 3, lng: 4, address: 'Destination'),
    );
    for (final phase in <RideManagementState>[
      const EnRouteToPickup(
        rideRequest: request,
        rideId: 'ride-123',
        action: TripActionFeedback.submitting(RideCommand.arriveAtPickup),
      ),
      const EnRouteToDestination(
        rideRequest: request,
        rideId: 'ride-123',
        action: TripActionFeedback.awaitingConfirmation(RideCommand.complete),
      ),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await home(tester, phase);
      expect(
        tester
            .widget<GenericRouteMap>(find.byType(GenericRouteMap))
            .isActionPending,
        isTrue,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'restored map without GPS shows trip destination without a fake location',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GenericRouteMap(
            destinationAddress: 'Pickup address',
            destinationLat: 1,
            destinationLng: 2,
            currentLocation: null,
            polylines: const {},
            buttonLabel: 'Arrived',
            onArrived: () {},
            mapTitle: 'En Route to Pickup',
          ),
        ),
      );
      expect(find.text('Pickup address'), findsOneWidget);
      expect(
        find.text('Waiting for your GPS location. Your trip is still active.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
