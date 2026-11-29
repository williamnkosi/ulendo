// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rider_app/home/trip_status_view.dart';
import 'package:rider_app/trip_management_bloc/trip_management_state.dart';

void main() {
  testWidgets('ride loading shows progress without fabricated trip details', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TripStatusView(state: TripLoading(rideId: 'ride-123')),
        ),
      ),
    );
    expect(find.text('Loading your ride'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Ride completed'), findsNothing);
  });
}
