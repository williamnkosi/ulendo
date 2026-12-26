import 'package:flutter/material.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'activity_widgets.dart';

class CurrentRidePage extends StatelessWidget {
  const CurrentRidePage({super.key, required this.trip});

  final ActiveTrip trip;

  String _statusLabel(RideStatus status) => switch (status) {
    RideStatus.requested => 'Finding a driver',
    RideStatus.offered => 'Driver notified',
    RideStatus.accepted => 'Driver on the way',
    RideStatus.arrived => 'Driver arrived',
    RideStatus.inProgress => 'Ride in progress',
    RideStatus.completed => 'Completed',
    RideStatus.cancelled => 'Cancelled',
    RideStatus.expired => 'Expired',
    RideStatus.declined => 'Declined',
  };

  @override
  Widget build(BuildContext context) {
    final driver = trip.driverDetails;
    return Scaffold(
      appBar: AppBar(title: const Text('Current ride')),
      body: ActivityBody(
        children: [
          ActivityHeading(_statusLabel(trip.status)),
          ActivityCard(
            child: RideRoute(
              pickup: trip.pickup.address,
              destination: trip.dropoff.address,
            ),
          ),
          if (driver != null) ...[
            const ActivityHeading('Your driver'),
            ActivityCard(
              child: RideField(
                label: driver.name,
                value:
                    '${driver.vehicleColor} ${driver.vehicleMake} ${driver.vehicleModel} · ${driver.plate}',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
