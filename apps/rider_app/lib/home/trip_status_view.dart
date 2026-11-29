import 'package:flutter/material.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../trip_management_bloc/trip_management_state.dart';
import 'trip_map.dart';
import '../trip_management_bloc/trip_management_bloc.dart';
import '../trip_management_bloc/trip_management_event.dart';

/// Displays only progress confirmed by the backend.
class TripStatusView extends StatelessWidget {
  const TripStatusView({required this.state, super.key});

  final TripManagementState state;

  @override
  Widget build(BuildContext context) {
    final (title, message, waiting) = switch (state) {
      TripInitial() => (
        'Request a ride',
        'Choose your pickup and destination.',
        false,
      ),
      TripRequesting() => (
        'Requesting your ride',
        'Sending your request…',
        true,
      ),
      TripLoading() => (
        'Loading your ride',
        'Getting the latest ride details…',
        true,
      ),
      TripSearching() => (
        'Finding a driver',
        'Searching for an available driver…',
        true,
      ),
      TripOffered() => (
        'Finding a driver',
        'Waiting for a driver to accept…',
        true,
      ),
      TripAccepted() => (
        'Driver on the way',
        'Your driver is heading to your pickup.',
        false,
      ),
      WaitingForPickup() => (
        'Driver has arrived',
        'Meet your driver at the pickup location.',
        false,
      ),
      TripInProgress() => (
        'Ride in progress',
        'You’re on your way to your destination.',
        false,
      ),
      TripCompleted() => (
        'Ride completed',
        'You have arrived at your destination.',
        false,
      ),
      TripCancelling() => ('Cancelling your ride', 'Please wait…', true),
      TripEnded(:final trip) => (
        switch (trip.status) {
          RideStatus.cancelled => 'Ride cancelled',
          RideStatus.declined => 'Driver declined',
          _ => trip.driverId == null ? 'No driver available' : 'Offer expired',
        },
        switch (trip.status) {
          RideStatus.cancelled => 'Your ride has been cancelled.',
          RideStatus.declined =>
            'The driver declined. You can request another ride.',
          _ =>
            trip.driverId == null
                ? 'No driver was available. Please try requesting another ride.'
                : 'The driver did not accept in time. You can request another ride.',
        },
        false,
      ),
      TripError(:final message) => (
        'Unable to update your ride',
        message,
        false,
      ),
    };
    final trip = state.activeTrip;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (waiting)
            const Padding(
              padding: EdgeInsets.only(bottom: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          Text(message),
          if (state case TripError(canRetryTracking: true))
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: ElevatedButton(
                onPressed: () => context.read<TripManagementBloc>().add(
                  const RetryTripTrackingEvent(),
                ),
                child: const Text('Retry ride update'),
              ),
            ),
          if (state case TripError(canRetryOutcome: true))
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: ElevatedButton(
                onPressed: () => context.read<TripManagementBloc>().add(
                  const RetryTripOutcomeEvent(),
                ),
                child: const Text('Retry ride outcome'),
              ),
            ),
          if (trip != null && state is! TripEnded) ...[
            if ([
              RideStatus.accepted,
              RideStatus.arrived,
              RideStatus.inProgress,
              RideStatus.completed,
            ].contains(trip.status)) ...[
              const SizedBox(height: 24),
              if (trip.driverDetails case final details?)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Your driver',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(details.name),
                        Text(
                          '${details.vehicleColor} ${details.vehicleMake} ${details.vehicleModel}',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Plate: ${details.plate}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                )
              else
                const Text('Driver and vehicle details unavailable.'),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 280,
              child: TripMap(key: ValueKey(trip.rideId), trip: trip),
            ),
            if (trip.driverId != null && trip.driverLocation == null)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Waiting for your driver’s location…'),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.trip_origin),
              title: const Text('Pickup'),
              subtitle: Text(trip.pickup.address),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.location_on),
              title: const Text('Destination'),
              subtitle: Text(trip.dropoff.address),
            ),
          ],
          if (trip?.status.canCancel == true &&
              !(state is TripError && (state as TripError).canRetryOutcome))
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: OutlinedButton(
                onPressed: state is TripCancelling || state is TripLoading
                    ? null
                    : () => context.read<TripManagementBloc>().add(
                        const CancelTripEvent(),
                      ),
                child: Text(
                  state is TripCancelling ? 'Cancelling…' : 'Cancel ride',
                ),
              ),
            ),
          if (state is TripCompleted || state is TripEnded)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: ElevatedButton(
                onPressed: () {
                  context.read<TripManagementBloc>().add(
                    const DismissTripCompletionEvent(),
                  );
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                child: const Text('Back to Home'),
              ),
            ),
        ],
      ),
    );
  }
}
