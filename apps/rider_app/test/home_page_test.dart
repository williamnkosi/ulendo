import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    show GooglePlacesAutoCompleteTextFormField;
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/home/home_page.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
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

class _MockTripBloc extends MockBloc<TripManagementEvent, TripManagementState>
    implements TripManagementBloc {}

class _MockPermissionsBloc extends MockBloc<PermissionsEvent, PermissionsState>
    implements PermissionsBloc {}

class _MockLocationRepository extends Mock implements RideLocationRepository {}

void main() {
  const riderLocation = Location(
    lat: -13.9626,
    lng: 33.7741,
    address: 'Kamuzu Procession Rd, Lilongwe',
  );

  late _MockTripBloc tripBloc;
  late _MockPermissionsBloc permissionsBloc;
  late _MockLocationRepository locationRepository;

  setUp(() {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = _FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
    dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');

    tripBloc = _MockTripBloc();
    permissionsBloc = _MockPermissionsBloc();
    locationRepository = _MockLocationRepository();

    when(() => tripBloc.state).thenReturn(const TripInitial());
    when(() => permissionsBloc.state)
        .thenReturn(const PermissionsRiderGranted());
    when(() => locationRepository.resolveCurrentLocation())
        .thenAnswer((_) async => riderLocation);
    when(() => locationRepository.watchCoordinates())
        .thenAnswer((_) => const Stream.empty());

    addTearDown(() async {
      await tripBloc.close();
      await permissionsBloc.close();
      dotenv.clean();
    });
  });

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<TripManagementBloc>.value(value: tripBloc),
            BlocProvider<PermissionsBloc>.value(value: permissionsBloc),
          ],
          child: HomePage(locationRepository: locationRepository),
        ),
      ),
    );
  }

  testWidgets('renders live map centered on rider with pickup marker', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.pumpAndSettle();

    expect(find.text('Home Screen'), findsNothing);
    expect(find.byType(GoogleMap), findsOneWidget);
    expect(find.text('Pickup: Kamuzu Procession Rd, Lilongwe'), findsOneWidget);
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.text('Request a Ride'), findsOneWidget);

    final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
    expect(map.myLocationEnabled, isTrue);
    expect(map.markers.map((m) => m.markerId.value), contains('rider_pickup'));
    final marker = map.markers.firstWhere(
      (m) => m.markerId.value == 'rider_pickup',
    );
    expect(marker.position, const LatLng(-13.9626, 33.7741));
  });

  testWidgets(
    'tapping Where to opens RideRequestPage with GPS pickup pre-populated',
    (tester) async {
      await pumpHome(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home_where_to_button')));
      await tester.pumpAndSettle();

      expect(find.text('Pickup Location'), findsOneWidget);
      expect(find.text('Drop-off Location'), findsOneWidget);
      expect(find.text('Use my current location'), findsOneWidget);

      final fields = tester
          .widgetList<GooglePlacesAutoCompleteTextFormField>(
            find.byType(GooglePlacesAutoCompleteTextFormField),
          )
          .toList();
      expect(
        fields[0].textEditingController!.text,
        'Kamuzu Procession Rd, Lilongwe',
      );
    },
  );

  testWidgets('recenter button triggers fresh location resolution', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.pumpAndSettle();

    verify(() => locationRepository.resolveCurrentLocation()).called(1);

    await tester.tap(find.byTooltip('Center on my location'));
    await tester.pumpAndSettle();

    verify(() => locationRepository.resolveCurrentLocation()).called(1);
  });

  testWidgets(
    'shows user-safe error with retry when GPS fails while keeping manual request accessible',
    (tester) async {
      when(() => locationRepository.resolveCurrentLocation()).thenThrow(
        const RiderLocationException(
          RiderLocationFailureReason.serviceDisabled,
          'Location services are off. Turn on GPS or enter your pickup manually.',
        ),
      );

      await pumpHome(tester);
      await tester.pumpAndSettle();

      expect(find.byType(GoogleMap), findsOneWidget);
      expect(
        find.text(
          'Location services are off. Turn on GPS or enter your pickup manually.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Request a Ride'));
      await tester.pumpAndSettle();
      expect(find.text('Pickup Location'), findsOneWidget);
    },
  );

  testWidgets('shows active trip view when a trip is in progress', (
    tester,
  ) async {
    when(() => tripBloc.state).thenReturn(
      TripManagementState.fromTrip(
        const ActiveTrip(
          rideId: 'ride-1',
          riderId: 'rider-1',
          driverId: 'driver-1',
          status: RideStatus.accepted,
          pickup: riderLocation,
          dropoff: Location(lat: -13.98, lng: 33.79, address: 'Gateway Mall'),
        ),
      ),
    );

    await pumpHome(tester);
    await tester.pumpAndSettle();

    expect(find.text('Your Ride'), findsOneWidget);
    expect(find.text('Driver on the way'), findsOneWidget);
    expect(find.text('Where to?'), findsNothing);
  });
}
