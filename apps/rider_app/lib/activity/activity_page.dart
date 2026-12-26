import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'activity_widgets.dart';
import 'current_ride_page.dart';
import 'past_rides_page.dart';

class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key});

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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Activity')),
    body: ActivityBody(
      children: [
        const ActivityHeading('Current ride'),
        BlocBuilder<TripManagementBloc, TripManagementState>(
          builder: (context, tripState) {
            final activeTrip = switch (tripState) {
              TripCompleted() || TripEnded() => null,
              _ => tripState.activeTrip,
            };
            if (activeTrip == null) {
              return const ActivityCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No current ride'),
                    SizedBox(height: 8),
                    Text('Request a ride from the Home tab.'),
                  ],
                ),
              );
            }
            final driver = activeTrip.driverDetails;
            final statusLabel = _statusLabel(activeTrip.status);
            return ActivityCard(
              semanticLabel:
                  'View current ride. $statusLabel. From ${activeTrip.pickup.address} to ${activeTrip.dropoff.address}.',
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CurrentRidePage(trip: activeTrip),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    statusLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  RideRoute(
                    pickup: activeTrip.pickup.address,
                    destination: activeTrip.dropoff.address,
                  ),
                  if (driver != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${driver.name}\n${driver.vehicleColor} ${driver.vehicleMake} ${driver.vehicleModel} · ${driver.plate}',
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('View current ride →'),
                ],
              ),
            );
          },
        ),
        const ActivityHeading('Your history'),
        BlocBuilder<RideHistoryCubit, RideHistoryState>(
          builder: (context, historyState) => switch (historyState) {
            RideHistoryInitial() || RideHistoryLoading() => const ActivityCard(
              child: Center(child: CircularProgressIndicator()),
            ),
            RideHistoryFailure(:final message) => ActivityCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => context.read<RideHistoryCubit>().retry(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            RideHistoryLoaded(:final rides) => ActivityCard(
              semanticLabel:
                  'View past rides. ${rides.length} completed rides.',
              onTap: () {
                final cubit = context.read<RideHistoryCubit>();
                Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => BlocProvider<RideHistoryCubit>.value(
                      value: cubit,
                      child: const PastRidesPage(),
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Past rides'),
                  const SizedBox(height: 8),
                  Text(
                    rides.isEmpty
                        ? 'No completed rides yet'
                        : '${rides.length} completed ${rides.length == 1 ? 'ride' : 'rides'} →',
                  ),
                ],
              ),
            ),
          },
        ),
      ],
    ),
  );
}
