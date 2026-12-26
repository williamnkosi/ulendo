import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/earnings/earnings_page.dart';
import 'package:driver_app/home/widgets/driver_readiness_panel.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

class _MockRideHistoryRepository extends Mock
    implements RideHistoryRepository {}

class _MockRideManagementBloc
    extends MockBloc<RideManagementEvent, RideManagementState>
    implements RideManagementBloc {}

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

  late _MockRideHistoryRepository historyRepo;
  late _MockRideManagementBloc rideBloc;
  late StreamController<List<RideHistoryItem>> historyController;
  late RideHistoryCubit historyCubit;

  Future<void> pumpEarnings(WidgetTester tester) async {
    historyRepo = _MockRideHistoryRepository();
    rideBloc = _MockRideManagementBloc();
    historyController = StreamController<List<RideHistoryItem>>.broadcast();

    when(() => rideBloc.isOnline).thenReturn(false);
    when(() => rideBloc.canChangeAvailability).thenReturn(false);
    whenListen(
      rideBloc,
      const Stream<RideManagementState>.empty(),
      initialState: const RideManagementState.offline(),
    );
    when(
      () => historyRepo.watchCompletedRides(
        uid: 'driver-1',
        role: RideHistoryRole.driver,
        limit: 25,
      ),
    ).thenAnswer((_) => historyController.stream);

    historyCubit = RideHistoryCubit(
      repository: historyRepo,
      role: RideHistoryRole.driver,
    )..watch('driver-1');

    addTearDown(() async {
      await historyCubit.close();
      await historyController.close();
    });

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<RideManagementBloc>.value(value: rideBloc),
          BlocProvider<RideHistoryCubit>.value(value: historyCubit),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const DriverOnlineReadiness(
            allowed: false,
            driverId: 'driver-1',
            child: DriverEarningsPage(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows loading, error retry, empty state, and trip details', (
    tester,
  ) async {
    await pumpEarnings(tester);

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

    historyController.add(const [sampleRide]);
    await tester.pumpAndSettle();

    expect(find.text('Completed rides (1)'), findsOneWidget);
    expect(find.text('City Centre, Lilongwe'), findsOneWidget);
    expect(find.text('From Area 3, Lilongwe'), findsOneWidget);
    expect(find.text('Ride ID: ride-1'), findsOneWidget);

    await tester.tap(find.text('City Centre, Lilongwe'));
    await tester.pumpAndSettle();

    expect(find.byType(DriverRideHistoryDetailsPage), findsOneWidget);
    expect(find.text('Trip details'), findsOneWidget);
    expect(find.text('Area 3, Lilongwe'), findsOneWidget);
    expect(find.text('City Centre, Lilongwe'), findsOneWidget);
    expect(find.text('Ride ID: ride-1'), findsOneWidget);
  });
}
