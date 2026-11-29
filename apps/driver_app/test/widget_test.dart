import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/home/home_page.dart';
import 'package:driver_app/home/widgets/generic_route_map.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

class MockRides extends MockBloc<RideManagementEvent, RideManagementState>
    implements RideManagementBloc {}

class MockPermissions extends MockBloc<PermissionsEvent, PermissionsState>
    implements PermissionsBloc {}

void main() {
  late MockRides rides;
  late MockPermissions permissions;

  setUpAll(() => registerFallbackValue(const RetrySyncEvent()));
  setUp(() {
    rides = MockRides();
    permissions = MockPermissions();
    when(() => rides.isOnline).thenReturn(false);
    when(() => rides.canChangeAvailability).thenReturn(false);
    whenListen(
      permissions,
      const Stream<PermissionsState>.empty(),
      initialState: const PermissionsDriverGranted(),
    );
  });

  Future<void> home(WidgetTester tester, RideManagementState state) async {
    whenListen(
      rides,
      const Stream<RideManagementState>.empty(),
      initialState: state,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RideManagementBloc>.value(value: rides),
            BlocProvider<PermissionsBloc>.value(value: permissions),
          ],
          child: const DriverHomePage(),
        ),
      ),
    );
  }

  testWidgets('startup shows synchronization instead of an offline screen', (
    tester,
  ) async {
    await home(tester, const Synchronizing());
    expect(find.text('Synchronizing your trip…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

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
