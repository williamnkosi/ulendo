import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/home/trip_status_view.dart';
import 'package:rider_app/trip_management_bloc/trip_management_state.dart';
import 'package:ulendo_models/ulendo_models.dart';

void main() {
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
}
