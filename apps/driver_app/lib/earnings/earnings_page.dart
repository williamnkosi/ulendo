import 'package:driver_app/home/widgets/location_tracking_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/theme/tokens/app_radii.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDateTime(DateTime dateTime) {
  final month = _months[dateTime.month - 1];
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '${dateTime.day} $month ${dateTime.year} · $hour:$minute';
}

/// Completed-trips history screen for the driver's Earnings tab.
class DriverEarningsPage extends StatelessWidget {
  const DriverEarningsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Earnings'),
        actions: const [LocationTrackingToggle()],
      ),
      body: SafeArea(
        child: BlocBuilder<RideHistoryCubit, RideHistoryState>(
          builder: (context, state) => switch (state) {
            RideHistoryInitial() || RideHistoryLoading() => const Center(
              child: CircularProgressIndicator(),
            ),
            RideHistoryFailure(:final message) => Center(
              child: Padding(
                padding: EdgeInsets.all(spacing.l),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message, textAlign: TextAlign.center),
                    SizedBox(height: spacing.m),
                    ElevatedButton(
                      onPressed: () => context.read<RideHistoryCubit>().retry(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            RideHistoryLoaded(:final rides) when rides.isEmpty => Center(
              child: Padding(
                padding: EdgeInsets.all(spacing.l),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'No completed rides yet',
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: spacing.s),
                    const Text(
                      'Your completed trips will appear here.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            RideHistoryLoaded(:final rides) => ListView.separated(
              padding: EdgeInsets.all(spacing.l),
              itemCount: rides.length + 1,
              separatorBuilder: (_, _) => SizedBox(height: spacing.m),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    'Completed rides (${rides.length})',
                    style: theme.textTheme.titleLarge,
                  );
                }
                final ride = rides[index - 1];
                return Material(
                  color: theme.colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: theme.dividerColor),
                    borderRadius: BorderRadius.circular(radii.m),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            DriverRideHistoryDetailsPage(ride: ride),
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(spacing.m),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatDateTime(ride.completedDateTime),
                            style: theme.textTheme.bodySmall,
                          ),
                          SizedBox(height: spacing.xs),
                          Text(
                            ride.dropoff.address,
                            style: theme.textTheme.titleMedium,
                          ),
                          SizedBox(height: spacing.xs),
                          Text('From ${ride.pickup.address}'),
                          SizedBox(height: spacing.s),
                          Text(
                            'Ride ID: ${ride.rideId}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          },
        ),
      ),
    );
  }
}

class DriverRideHistoryDetailsPage extends StatelessWidget {
  const DriverRideHistoryDetailsPage({super.key, required this.ride});

  final RideHistoryItem ride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;

    return Scaffold(
      appBar: AppBar(title: const Text('Trip details')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(spacing.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Completed', style: theme.textTheme.titleLarge),
              SizedBox(height: spacing.xs),
              Text(_formatDateTime(ride.completedDateTime)),
              SizedBox(height: spacing.xs),
              Text('Ride ID: ${ride.rideId}'),
              SizedBox(height: spacing.l),
              Material(
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(radii.m),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: EdgeInsets.all(spacing.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pickup', style: theme.textTheme.labelLarge),
                      SizedBox(height: spacing.xs),
                      Text(
                        ride.pickup.address,
                        style: theme.textTheme.bodyLarge,
                      ),
                      SizedBox(height: spacing.m),
                      Text('Destination', style: theme.textTheme.labelLarge),
                      SizedBox(height: spacing.xs),
                      Text(
                        ride.dropoff.address,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
