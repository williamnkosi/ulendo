import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

import '../../account/driver_permission_setup.dart';
import '../../account/driver_registration_cubit.dart';
import '../../notifications/bloc/notification_hub_bloc.dart';
import '../../rides/bloc/ride_management_bloc.dart';
import '../driver_gps_cubit.dart';

bool driverAlertsConnected(NotificationHubState state) => switch (state) {
  FCMReady(:final fcmToken) => fcmToken != null && fcmToken.isNotEmpty,
  NotificationReceivedState() => true,
  _ => false,
};

class DriverOnlineReadiness extends InheritedWidget {
  const DriverOnlineReadiness({
    super.key,
    required this.allowed,
    required this.driverId,
    this.enrolled = true,
    required super.child,
  });
  final bool allowed;
  final String driverId;
  final bool enrolled;
  static DriverOnlineReadiness? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DriverOnlineReadiness>();
  @override
  bool updateShouldNotify(DriverOnlineReadiness oldWidget) =>
      allowed != oldWidget.allowed ||
      driverId != oldWidget.driverId ||
      enrolled != oldWidget.enrolled;
}

class DriverReadinessPanel extends StatelessWidget {
  const DriverReadinessPanel({super.key});
  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<PermissionsBloc, PermissionsState>(
    builder: (context, permissions) =>
        BlocBuilder<NotificationHubBloc, NotificationHubState>(
          builder: (context, alerts) =>
              BlocBuilder<RideManagementBloc, RideManagementState>(
                builder: (context, ride) {
                  if (ride is! Offline &&
                      ride is! Online &&
                      ride is! AvailabilityChanging &&
                      ride is! Synchronizing &&
                      ride is! SyncFailure &&
                      ride is! RideManagementError) {
                    return const SizedBox.shrink();
                  }
                  final access = driverAccessGranted(permissions);
                  final connected = driverAlertsConnected(alerts);
                  final gps = context.watch<DriverGpsCubit>().state;
                  final rides = context.read<RideManagementBloc>();
                  final enrolled =
                      DriverOnlineReadiness.of(context)?.enrolled == true;
                  final ready =
                      enrolled &&
                      access &&
                      connected &&
                      gps is DriverGpsAvailable &&
                      rides.canChangeAvailability;
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.32,
                    ),
                    child: SingleChildScrollView(
                      child: Card(
                        margin: const EdgeInsets.all(12),
                        child: ExpansionTile(
                          initiallyExpanded: !access || !connected,
                          title: Text(
                            rides.isOnline
                                ? 'You are online'
                                : ready
                                ? 'Ready to go online'
                                : 'Before you go online',
                          ),
                          subtitle: const Text('Check your driving readiness'),
                          childrenPadding: const EdgeInsets.all(16),
                          children: [
                            ListTile(
                              dense: true,
                              leading: Icon(Icons.check_circle_outline),
                              title: Text(
                                enrolled
                                    ? 'Registration complete'
                                    : 'Registration needs attention',
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: Icon(
                                access
                                    ? Icons.check_circle_outline
                                    : Icons.info_outline,
                              ),
                              title: Text(
                                access
                                    ? 'Permissions enabled'
                                    : 'Location and notification access needed',
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: Icon(
                                connected
                                    ? Icons.check_circle_outline
                                    : Icons.info_outline,
                              ),
                              title: Text(
                                connected
                                    ? 'Ride notifications connected'
                                    : 'Ride notifications not connected',
                              ),
                            ),
                            const Text(
                              'Your current location and connection are checked when you go online. You stay offline if either check fails.',
                            ),
                            ListTile(
                              dense: true,
                              leading: Icon(
                                gps is DriverGpsAvailable
                                    ? Icons.check_circle_outline
                                    : Icons.gps_off,
                              ),
                              title: Text(
                                gps is DriverGpsAvailable
                                    ? 'Location services on'
                                    : gps is DriverGpsChecking
                                    ? 'Checking location services…'
                                    : 'Location services need attention',
                              ),
                            ),
                            if (gps is! DriverGpsAvailable) ...[
                              TextButton(
                                onPressed: () => context
                                    .read<DriverGpsCubit>()
                                    .openSettings(),
                                child: const Text('GPS settings'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    context.read<DriverGpsCubit>().refresh(),
                                child: const Text('Check GPS again'),
                              ),
                            ],
                            if (!enrolled)
                              TextButton(
                                onPressed: () => context
                                    .read<DriverRegistrationCubit>()
                                    .load(),
                                child: const Text('Finish registration'),
                              ),
                            if (!access) ...[
                              TextButton(
                                onPressed: permissions is PermissionsLoading
                                    ? null
                                    : () => context.read<PermissionsBloc>().add(
                                        const RequestDriverPermissionsEvent(),
                                      ),
                                child: const Text('Enable permissions'),
                              ),
                              TextButton(
                                onPressed: permissions is PermissionsLoading
                                    ? null
                                    : () => context.read<PermissionsBloc>().add(
                                        const OpenAppSettingsEvent(),
                                      ),
                                child: const Text('App settings'),
                              ),
                            ],
                            if (access && !connected)
                              TextButton(
                                onPressed: alerts is FCMInitializing
                                    ? null
                                    : () => context
                                          .read<NotificationHubBloc>()
                                          .add(
                                            InitializeNotificationHubEvent(
                                              driverId:
                                                  DriverOnlineReadiness.of(
                                                    context,
                                                  )!.driverId,
                                            ),
                                          ),
                                child: Text(
                                  alerts is FCMInitializing
                                      ? 'Connecting notifications…'
                                      : 'Retry notifications',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
        ),
  );
}
