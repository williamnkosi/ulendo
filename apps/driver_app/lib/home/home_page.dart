import 'package:flutter/material.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:driver_app/home/widgets/live_location_map.dart';
import 'package:driver_app/home/widgets/generic_route_map.dart';
import 'package:driver_app/home/widgets/waiting_screen.dart';
import 'package:driver_app/home/widgets/ride_completed_screen.dart';
import 'package:driver_app/home/widgets/location_tracking_toggle.dart';
import 'package:driver_app/home/widgets/driver_offline_screen.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/rides/widgets/trip_action_feedback_banner.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

/// A placeholder screen for the Home feature/tab.
class DriverHomePage extends StatefulWidget {
  const DriverHomePage({super.key});

  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: const [LocationTrackingToggle()],
      ),
      body: BlocListener<PermissionsBloc, PermissionsState>(
        listener: (context, state) {
          if (state is PermissionsError) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(state.message)));
          }
          if (state is PermissionsSuccess &&
              state.deniedPermissions.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Some permissions were denied: ${state.deniedPermissions.map((p) => p.name).join(", ")}',
                ),
                action: SnackBarAction(
                  label: 'Settings',
                  onPressed: () {
                    // TODO: Open app settings
                  },
                ),
              ),
            );
          }
        },
        child: BlocBuilder<PermissionsBloc, PermissionsState>(
          builder: (context, state) {
            if (state is PermissionsDriverGranted) {
              return Column(
                children: [
                  const TripActionFeedbackBanner(),
                  Expanded(
                    child: BlocBuilder<RideManagementBloc, RideManagementState>(
                      builder: (context, rideState) {
                        if (rideState is Synchronizing) {
                          return const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 16),
                                Text('Synchronizing your trip…'),
                              ],
                            ),
                          );
                        }
                        if (rideState is SyncFailure ||
                            rideState is RideManagementError) {
                          final message = rideState is SyncFailure
                              ? rideState.message
                              : (rideState as RideManagementError).message;
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(message, textAlign: TextAlign.center),
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    onPressed: () => context
                                        .read<RideManagementBloc>()
                                        .add(const RetrySyncEvent()),
                                    child: const Text('Retry synchronization'),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        if (rideState is RideEnded) {
                          final bloc = context.read<RideManagementBloc>();
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(switch (rideState.status) {
                                  RideStatus.cancelled =>
                                    'The rider cancelled this ride.',
                                  RideStatus.declined =>
                                    'You declined this ride.',
                                  _ => 'This ride offer expired.',
                                }),
                                const SizedBox(height: 16),
                                ElevatedButton(
                                  onPressed: bloc.canChangeAvailability
                                      ? () =>
                                            bloc.add(const DismissEndedEvent())
                                      : null,
                                  child: const Text('Continue'),
                                ),
                              ],
                            ),
                          );
                        }
                        if (rideState is Offline) {
                          return const DriverOfflineScreen();
                        }
                        if (rideState is AvailabilityChanging) {
                          return rideState.goingOnline
                              ? const DriverOfflineScreen()
                              : const LiveLocationMap();
                        }
                        // Show generic route map for pickup navigation
                        if (rideState is EnRouteToPickup) {
                          return GenericRouteMap(
                            key: ValueKey(
                              rideState.rideId +
                                  rideState.runtimeType.toString(),
                            ),
                            destinationAddress:
                                rideState.rideRequest.pickup.address,
                            destinationLat: rideState.rideRequest.pickup.lat,
                            destinationLng: rideState.rideRequest.pickup.lng,
                            currentLocation: rideState.currentLocation,
                            polylines: rideState.polylines,
                            buttonLabel: 'Arrived at Pickup ✓',
                            isActionPending: rideState.action.isPending,
                            mapTitle: 'En Route to Pickup',
                            onArrived: () {
                              context.read<RideManagementBloc>().add(
                                const ArrivedAtPickupEvent(),
                              );
                            },
                          );
                        }
                        // Show waiting screen for passenger boarding
                        if (rideState is Waiting) {
                          return const WaitingScreen();
                        }
                        // Show generic route map for destination navigation
                        if (rideState is EnRouteToDestination) {
                          return GenericRouteMap(
                            key: ValueKey(
                              rideState.rideId +
                                  rideState.runtimeType.toString(),
                            ),
                            destinationAddress:
                                rideState.rideRequest.dropoff.address,
                            destinationLat: rideState.rideRequest.dropoff.lat,
                            destinationLng: rideState.rideRequest.dropoff.lng,
                            currentLocation: rideState.currentLocation,
                            polylines: rideState.polylines,
                            buttonLabel: 'Completed Ride ✓',
                            isActionPending: rideState.action.isPending,
                            mapTitle: 'En Route to Destination',
                            onArrived: () {
                              context.read<RideManagementBloc>().add(
                                const CompleteRideEvent(),
                              );
                            },
                          );
                        }
                        // Show ride completed summary screen
                        if (rideState is RideCompleted) {
                          return const RideCompletedScreen();
                        }
                        // Show general location map for Online and other states
                        return const LiveLocationMap();
                      },
                    ),
                  ),
                ],
              );
            }
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Driver Home'),
                  const SizedBox(height: 16),
                  if (state is PermissionsLoading)
                    const CircularProgressIndicator()
                  else
                    const Text('Checking permissions...'),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
