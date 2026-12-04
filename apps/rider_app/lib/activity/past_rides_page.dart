import 'package:flutter/material.dart';

import 'activity_demo_data.dart';
import 'activity_widgets.dart';
import 'ride_details_page.dart';

class PastRidesPage extends StatelessWidget {
  const PastRidesPage({super.key, required this.rides});
  final List<SamplePastRide> rides;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Past rides')),
    body: ActivityBody(
      children: [
        const SampleNotice(),
        if (rides.isEmpty) ...[
          const ActivityHeading('No past rides'),
          const Text('Sample completed rides will appear here.'),
        ] else ...[
          const ActivityHeading('Completed rides'),
          for (final ride in rides)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ActivityCard(
                semanticLabel:
                    'View sample completed ride. ${ride.dateTimeLabel}. From ${ride.pickup} to ${ride.destination}. ${ride.totalLabel}',
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => RideDetailsPage(ride: ride),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ride.dateTimeLabel),
                    const SizedBox(height: 8),
                    Text(
                      ride.destination,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text('From ${ride.pickup}'),
                    const SizedBox(height: 12),
                    const Text('Completed · Sample'),
                    const SizedBox(height: 8),
                    Text('Final total: ${ride.totalLabel}'),
                    const SizedBox(height: 12),
                    const Text('View ride details →'),
                  ],
                ),
              ),
            ),
        ],
      ],
    ),
  );
}
