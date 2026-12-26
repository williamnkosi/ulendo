import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';

import 'activity_widgets.dart';
import 'ride_details_page.dart';

class PastRidesPage extends StatelessWidget {
  const PastRidesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Past rides')),
    body: BlocBuilder<RideHistoryCubit, RideHistoryState>(
      builder: (context, state) => switch (state) {
        RideHistoryInitial() || RideHistoryLoading() => const Center(
          child: CircularProgressIndicator(),
        ),
        RideHistoryFailure(:final message) => ActivityBody(
          children: [
            const ActivityHeading('Unable to load rides'),
            Text(message),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.read<RideHistoryCubit>().retry(),
              child: const Text('Retry'),
            ),
          ],
        ),
        RideHistoryLoaded(:final rides) when rides.isEmpty =>
          const ActivityBody(
            children: [
              ActivityHeading('No past rides'),
              Text('Completed rides will appear here.'),
            ],
          ),
        RideHistoryLoaded(:final rides) => ActivityBody(
          children: [
            const ActivityHeading('Completed rides'),
            for (final ride in rides)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ActivityCard(
                  semanticLabel:
                      'View completed ride. ${formatRideDateTime(ride.completedDateTime)}. From ${ride.pickup.address} to ${ride.dropoff.address}.',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => RideDetailsPage(ride: ride),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(formatRideDateTime(ride.completedDateTime)),
                      const SizedBox(height: 8),
                      Text(
                        ride.dropoff.address,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text('From ${ride.pickup.address}'),
                      const SizedBox(height: 12),
                      const Text('Completed'),
                      const SizedBox(height: 12),
                      const Text('View ride details →'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      },
    ),
  );
}
