import 'package:flutter/material.dart';

import 'activity_demo_data.dart';
import 'activity_widgets.dart';

class CurrentRidePage extends StatelessWidget {
  const CurrentRidePage({super.key, required this.ride});
  final SampleCurrentRide ride;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Current ride')),
    body: ActivityBody(
      children: [
        const SampleNotice(message: 'This is a preview with no live tracking.'),
        ActivityHeading('${ride.statusLabel} · Sample'),
        ActivityCard(
          child: RideRoute(pickup: ride.pickup, destination: ride.destination),
        ),
        const ActivityHeading('Your driver'),
        ActivityCard(
          child: RideField(label: ride.driverName, value: ride.vehicleLabel),
        ),
      ],
    ),
  );
}
