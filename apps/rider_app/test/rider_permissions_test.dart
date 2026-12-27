import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:mocktail/mocktail.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rider_app/home/home_page.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';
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

class MockTrips extends Mock implements TripManagementRepository {}

class MockLocations extends Mock implements RideLocationRepository {}

class FakePermissions implements PermissionsService {
  final statuses = <RideSharingPermission, PermissionStatus>{};
  bool canOpen = true;
  bool failChecks = false;
  int settingsCalls = 0;
  int checks = 0;

  @override
  Future<PermissionStatus> getPermissionStatus(
    RideSharingPermission permission,
  ) async {
    checks++;
    if (failChecks) throw StateError('Permission service unavailable');
    return statuses[permission] ?? PermissionStatus.granted;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsCalls++;
    return canOpen;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakePermissions service;
  late MockLocations locations;
  late PermissionsBloc permissions;
  late TripManagementBloc trips;

  setUp(() {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = _FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
    dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
    service = FakePermissions();
    locations = MockLocations();
    when(() => locations.resolveCurrentLocation()).thenAnswer(
      (_) async => const Location(
        lat: -13.9626,
        lng: 33.7741,
        address: 'City Centre, Lilongwe',
      ),
    );
    when(() => locations.watchCoordinates())
        .thenAnswer((_) => const Stream.empty());
  });
  tearDown(() async {
    await permissions.close();
    await trips.close();
    dotenv.clean();
  });
  Future<void> render(WidgetTester tester) async {
    permissions = PermissionsBloc(permissionsService: service);
    final repository = MockTrips();
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => const Stream.empty());
    trips = TripManagementBloc(repository: repository);
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: permissions),
            BlocProvider.value(value: trips),
          ],
          child: HomePage(locationRepository: locations),
        ),
      ),
    );
  }

  testWidgets(
    'denied status persists and Settings launches the shared action',
    (tester) async {
      service.statuses[RideSharingPermission.fineLocation] =
          PermissionStatus.permanentlyDenied;
      await render(tester);
      permissions.add(const CheckRiderPermissionsEvent());
      await tester.pumpAndSettle();
      expect(find.textContaining('Location: not allowed'), findsOneWidget);
      expect(find.textContaining('Notifications: allowed'), findsOneWidget);
      expect(find.text('Checking permissions…'), findsNothing);
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Settings'), findsOneWidget);
      await tester.ensureVisible(find.text('Settings'));
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(service.settingsCalls, 1);
      expect(find.textContaining('Location: not allowed'), findsOneWidget);
    },
  );

  testWidgets('returning from Settings rechecks permission changes', (
    tester,
  ) async {
    service.statuses[RideSharingPermission.notifications] =
        PermissionStatus.denied;
    await render(tester);
    permissions.add(const CheckRiderPermissionsEvent());
    await tester.pumpAndSettle();
    expect(find.textContaining('Notifications: not allowed'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    service.statuses.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      find.text('Location and notifications are allowed.'),
      findsOneWidget,
    );
    expect(find.text('Settings'), findsNothing);
    expect(service.checks, 4);
  });

  testWidgets(
    'failed Settings launch stays readable and manual entry is accessible',
    (tester) async {
      service.canOpen = false;
      service.statuses[RideSharingPermission.fineLocation] =
          PermissionStatus.denied;
      await render(tester);
      permissions.add(const CheckRiderPermissionsEvent());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Settings'));
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Unable to open Settings'), findsOneWidget);
      await tester.tap(find.text('Request a Ride'));
      await tester.pumpAndSettle();
      expect(find.text('Pickup Location'), findsOneWidget);
      expect(find.text('Drop-off Location'), findsOneWidget);
      expect(find.text('Search Rides'), findsOneWidget);
    },
  );

  testWidgets('permission check failure provides a working retry', (
    tester,
  ) async {
    service.failChecks = true;
    await render(tester);
    await tester.ensureVisible(find.text('Check permissions'));
    await tester.tap(find.text('Check permissions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Failed to check permissions'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    service.failChecks = false;
    await tester.ensureVisible(find.text('Check permissions'));
    await tester.tap(find.text('Check permissions'));
    await tester.pumpAndSettle();
    expect(
      find.text('Location and notifications are allowed.'),
      findsOneWidget,
    );
  });
}
