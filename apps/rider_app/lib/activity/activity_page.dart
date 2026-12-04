import 'package:flutter/material.dart';

import 'activity_demo_data.dart';
import 'activity_widgets.dart';
import 'current_ride_page.dart';
import 'past_rides_page.dart';

class ActivityPage extends StatelessWidget {
  const ActivityPage({
    super.key,
    this.currentRide = sampleCurrentRide,
    this.pastRides = samplePastRides,
  });
  final SampleCurrentRide currentRide;
  final List<SamplePastRide> pastRides;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Activity')),
    body: ActivityBody(
      children: [
        const SampleNotice(),
        const ActivityHeading('Current ride'),
        ActivityCard(
          semanticLabel:
              'View sample current ride. ${currentRide.statusLabel}. From ${currentRide.pickup} to ${currentRide.destination}. Driver ${currentRide.driverName}. ${currentRide.vehicleLabel}',
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CurrentRidePage(ride: currentRide),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${currentRide.statusLabel} · Sample',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              RideRoute(
                pickup: currentRide.pickup,
                destination: currentRide.destination,
              ),
              const SizedBox(height: 16),
              Text('${currentRide.driverName}\n${currentRide.vehicleLabel}'),
              const SizedBox(height: 16),
              const Text('View current ride →'),
            ],
          ),
        ),
        const ActivityHeading('Your history'),
        ActivityCard(
          semanticLabel: 'View past rides. Sample completed rides',
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PastRidesPage(rides: pastRides),
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Past rides'),
              SizedBox(height: 8),
              Text('Browse sample completed rides →'),
            ],
          ),
        ),
      ],
    ),
  );
}
