import 'package:flutter/material.dart';

import 'activity_demo_data.dart';
import 'activity_widgets.dart';

class RideDetailsPage extends StatelessWidget {
  const RideDetailsPage({super.key, required this.ride});
  final SamplePastRide ride;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ride details')),
    body: ActivityBody(
      children: [
        const SampleNotice(),
        const ActivityHeading('Completed · Sample'),
        Text(ride.dateTimeLabel),
        const SizedBox(height: 8),
        Text('Reference: ${ride.reference}'),
        const ActivityHeading('Your route'),
        ActivityCard(
          child: RideRoute(pickup: ride.pickup, destination: ride.destination),
        ),
        const ActivityHeading('Your driver'),
        ActivityCard(
          child: RideField(label: ride.driverName, value: ride.vehicleLabel),
        ),
        const ActivityHeading('Sample receipt'),
        ActivityCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('For preview only'),
              const SizedBox(height: 16),
              Text('Reference: ${ride.reference}'),
              const SizedBox(height: 8),
              Text(ride.dateTimeLabel),
              const SizedBox(height: 16),
              RideField(
                label: 'Payment method',
                value: ride.paymentMethodLabel,
              ),
              const Divider(height: 32),
              for (final line in ride.fareLines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 4,
                    children: [Text(line.label), Text(line.amountLabel)],
                  ),
                ),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Final total: ${ride.totalLabel}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
