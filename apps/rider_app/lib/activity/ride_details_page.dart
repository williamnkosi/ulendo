import 'package:flutter/material.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'activity_widgets.dart';

class RideDetailsPage extends StatelessWidget {
  const RideDetailsPage({super.key, required this.ride});

  final RideHistoryItem ride;

  @override
  Widget build(BuildContext context) {
    final driver = ride.driverDetails;
    final dateLabel = formatRideDateTime(ride.completedDateTime);
    return Scaffold(
      appBar: AppBar(title: const Text('Ride details')),
      body: ActivityBody(
        children: [
          const ActivityHeading('Completed'),
          Text(dateLabel),
          const SizedBox(height: 8),
          Text('Ride ID: ${ride.rideId}'),
          const ActivityHeading('Your route'),
          ActivityCard(
            child: RideRoute(
              pickup: ride.pickup.address,
              destination: ride.dropoff.address,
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
