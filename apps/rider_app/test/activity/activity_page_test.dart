import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/activity/activity_page.dart';
import 'package:rider_app/activity/current_ride_page.dart';
import 'package:rider_app/activity/past_rides_page.dart';
import 'package:rider_app/activity/ride_details_page.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

class _MockTripManagementRepository extends Mock
    implements TripManagementRepository {}

class _MockRideHistoryRepository extends Mock
    implements RideHistoryRepository {}

void main() {
  const activeTrip = ActiveTrip(
    rideId: 'active-1',
    riderId: 'rider-1',
    driverId: 'driver-1',
    status: RideStatus.accepted,
    pickup: Location(lat: -13.96, lng: 33.77, address: 'Kamuzu Central'),
    dropoff: Location(lat: -13.98, lng: 33.79, address: 'Gateway Mall'),
    driverDetails: DriverDetails(
      driverId: 'driver-1',
      name: 'Thoko Banda',
      vehicleMake: 'Toyota',
      vehicleModel: 'Corolla',
      vehicleColor: 'Silver',
      plate: 'LL 2048',
    ),
  );

  const pastRide = RideHistoryItem(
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
    driverDetails: DriverDetails(
      driverId: 'driver-1',
      name: 'Tadala Mbewe',
      vehicleMake: 'Toyota',
      vehicleModel: 'Vitz',
      vehicleColor: 'Blue',
      plate: 'LL 4721',
    ),
  );

  late _MockTripManagementRepository tripRepo;
  late _MockRideHistoryRepository historyRepo;
  late StreamController<String?> pointerController;
  late StreamController<ActiveTrip?> tripController;
  late StreamController<List<RideHistoryItem>> historyController;
  late TripManagementBloc tripBloc;
  late RideHistoryCubit historyCubit;

  Future<void> pumpActivity(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    tripRepo = _MockTripManagementRepository();
    historyRepo = _MockRideHistoryRepository();
    pointerController = StreamController<String?>.broadcast();
    tripController = StreamController<ActiveTrip?>.broadcast();
    historyController = StreamController<List<RideHistoryItem>>.broadcast();

    when(() => tripRepo.watchActiveRideId())
        .thenAnswer((_) => pointerController.stream);
    when(() => tripRepo.watchTrip(rideId: 'active-1'))
        .thenAnswer((_) => tripController.stream);
    when(
      () => historyRepo.watchCompletedRides(
        uid: 'rider-1',
        role: RideHistoryRole.rider,
        limit: 25,
      ),
    ).thenAnswer((_) => historyController.stream);

    tripBloc = TripManagementBloc(repository: tripRepo);
    historyCubit = RideHistoryCubit(
      repository: historyRepo,
      role: RideHistoryRole.rider,
    )..watch('rider-1');

    addTearDown(() async {
      await tripBloc.close();
      await historyCubit.close();
      await pointerController.close();
      await tripController.close();
      await historyController.close();
    });

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<TripManagementBloc>.value(value: tripBloc),
          BlocProvider<RideHistoryCubit>.value(value: historyCubit),
        ],
        child: MaterialApp(theme: buildAppTheme(), home: const ActivityPage()),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders live active ride and navigates to CurrentRidePage', (
    tester,
  ) async {
    await pumpActivity(tester);

    pointerController.add('active-1');
    await tester.pump();
    tripController.add(activeTrip);
    historyController.add(const [pastRide]);
    await tester.pumpAndSettle();

    expect(find.text('Sample activity'), findsNothing);
    expect(find.text('Driver on the way'), findsOneWidget);
    expect(find.text('Kamuzu Central'), findsOneWidget);
    expect(find.text('Gateway Mall'), findsOneWidget);
    expect(find.text('1 completed ride →'), findsOneWidget);

    await tester.tap(find.text('View current ride →'));
    await tester.pumpAndSettle();

    expect(find.byType(CurrentRidePage), findsOneWidget);
    expect(find.text('Driver on the way'), findsOneWidget);
    expect(find.text('Thoko Banda'), findsOneWidget);
    expect(find.text('Silver Toyota Corolla · LL 2048'), findsOneWidget);
  });

  testWidgets(
    'handles empty current ride, error retry, and past ride details',
    (tester) async {
      await pumpActivity(tester);

      expect(find.text('No current ride'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      historyController.addError(StateError('Offline'));
      await tester.pumpAndSettle();

      expect(
        find.text('Unable to load ride history. Please try again.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      historyController.add(const []);
      await tester.pumpAndSettle();

      expect(find.text('No completed rides yet'), findsOneWidget);

      await tester.tap(find.text('Past rides'));
      await tester.pumpAndSettle();
      expect(find.byType(PastRidesPage), findsOneWidget);
      expect(find.text('No past rides'), findsOneWidget);

      historyController.add(const [pastRide]);
      await tester.pumpAndSettle();

      expect(find.text('City Centre, Lilongwe'), findsOneWidget);
      expect(find.text('From Area 3, Lilongwe'), findsOneWidget);

      await tester.tap(find.text('View ride details →'));
      await tester.pumpAndSettle();

      expect(find.byType(RideDetailsPage), findsOneWidget);
      expect(find.text('Ride ID: ride-1'), findsOneWidget);
      expect(find.text('Tadala Mbewe'), findsOneWidget);
      expect(find.text('Blue Toyota Vitz · LL 4721'), findsOneWidget);
    },
  );
}
