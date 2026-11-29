import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:rider_app/home/trip_status_view.dart';
import 'package:rider_app/trip_management_bloc/trip_management_state.dart';
import 'package:ulendo_models/ulendo_models.dart';

class FakeMaps extends maps.GoogleMapsFlutterPlatform {
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) => const SizedBox();
}

void main() {
  setUp(() {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
  });
  ActiveTrip trip(RideStatus status) => ActiveTrip(
    rideId: 'ride-123',
    riderId: 'rider',
    driverId: 'driver',
    status: status,
    pickup: const Location(lat: 0, lng: 0, address: 'Pickup address'),
    dropoff: const Location(lat: 1, lng: 1, address: 'Destination address'),
  );

  testWidgets(
    'backend phase changes update progress and preserve route details',
    (tester) async {
      final titles = {
        RideStatus.requested: 'Finding a driver',
        RideStatus.offered: 'Finding a driver',
        RideStatus.accepted: 'Driver on the way',
        RideStatus.arrived: 'Driver has arrived',
        RideStatus.inProgress: 'Ride in progress',
        RideStatus.completed: 'Ride completed',
      };
      for (final entry in titles.entries) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TripStatusView(
                state: TripManagementState.fromTrip(trip(entry.key)),
              ),
            ),
          ),
        );
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('Pickup address'), findsOneWidget);
        expect(find.text('Destination address'), findsOneWidget);
        expect(find.text('Request a Ride'), findsNothing);
        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(
          map.markers.map((m) => m.markerId.value),
          containsAll(['pickup', 'destination']),
        );
        expect(map.markers.any((m) => m.markerId.value == 'driver'), isFalse);
      }
    },
  );

  testWidgets('loading does not display invented ride details', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TripStatusView(state: TripLoading(rideId: 'ride-123')),
        ),
      ),
    );
    expect(find.text('Loading your ride'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Pickup'), findsNothing);
    expect(find.text('Ride completed'), findsNothing);
  });

  testWidgets('driver marker follows the latest shared ride sample', (
    tester,
  ) async {
    for (final latitude in [10.0, 11.0]) {
      final snapshot = trip(RideStatus.accepted).copyWith(
        driverLocation: DriverLocation(
          latitude: latitude,
          longitude: 20,
          updatedAt: 1000,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripStatusView(state: TripManagementState.fromTrip(snapshot)),
          ),
        ),
      );
      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      final driver = map.markers.singleWhere(
        (m) => m.markerId.value == 'driver',
      );
      expect(driver.position, LatLng(latitude, 20));
      expect(find.text('Waiting for your driver’s location…'), findsNothing);
    }
  });
}
