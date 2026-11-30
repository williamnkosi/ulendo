import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';

import '../bloc/ride_management_bloc.dart';
import '../../home/widgets/driver_readiness_panel.dart';

/// Persistent recovery controls leave the confirmed trip underneath them.
class DriverRecoveryPanel extends StatefulWidget {
  const DriverRecoveryPanel({this.observeLifecycle = true, super.key});
  final bool observeLifecycle;

  @override
  State<DriverRecoveryPanel> createState() => _DriverRecoveryPanelState();
}

class _DriverRecoveryPanelState extends State<DriverRecoveryPanel>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    if (widget.observeLifecycle) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (widget.observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    context.read<PermissionsBloc>().add(const CheckDriverPermissionsEvent());
    final rides = context.read<RideManagementBloc>();
    if (rides.isOnline) rides.add(const RetryTrackingEvent());
  }

  Widget _warning(String message, List<Widget> actions) => Material(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(liveRegion: true, child: Text(message)),
          Wrap(alignment: WrapAlignment.end, children: actions),
        ],
      ),
    ),
  );

  TextButton _appSettings() => TextButton(
    onPressed: () =>
        context.read<PermissionsBloc>().add(const OpenAppSettingsEvent()),
    child: const Text('App settings'),
  );

  Future<void> _gpsSettings() async {
    try {
      if (await Geolocator.openLocationSettings()) return;
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Open your phone Settings and turn on location services.',
        ),
      ),
    );
  }

  String _name(RideSharingPermission permission) => switch (permission) {
    RideSharingPermission.fineLocation => 'location',
    RideSharingPermission.backgroundLocation => 'background location',
    RideSharingPermission.notifications => 'notifications',
    _ => permission.name,
  };

  @override
  Widget build(BuildContext context) {
    return BlocListener<PermissionsBloc, PermissionsState>(
      listener: (context, state) {
        if (widget.observeLifecycle &&
            state is PermissionsDriverGranted &&
            context.read<RideManagementBloc>().isOnline) {
          context.read<RideManagementBloc>().add(const RetryTrackingEvent());
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BlocBuilder<PermissionsBloc, PermissionsState>(
            builder: (context, state) {
              final message = switch (state) {
                PermissionsSuccess(:final deniedPermissions)
                    when deniedPermissions.isNotEmpty =>
                  'Enable ${deniedPermissions.map(_name).join(', ')} for reliable ride updates.',
                PermissionsError(:final message) => message,
                _ => null,
              };
              if (message == null) return const SizedBox.shrink();
              return _warning(message, [
                _appSettings(),
                TextButton(
                  onPressed: () => context.read<PermissionsBloc>().add(
                    const RequestDriverPermissionsEvent(),
                  ),
                  child: const Text('Retry permissions'),
                ),
              ]);
            },
          ),
          ValueListenableBuilder<String?>(
            valueListenable: context.read<RideManagementBloc>().trackingWarning,
            builder: (context, message, _) {
              if (message == null) return const SizedBox.shrink();
              final rides = context.read<RideManagementBloc>();
              return _warning(message, [
                _appSettings(),
                TextButton(
                  onPressed: _gpsSettings,
                  child: const Text('GPS settings'),
                ),
                TextButton(
                  onPressed:
                      !rides.isOnline &&
                          DriverOnlineReadiness.of(context)?.allowed != true
                      ? null
                      : () => rides.add(
                          rides.isOnline
                              ? const RetryTrackingEvent()
                              : const GoOnlineEvent(),
                        ),
                  child: Text(
                    rides.isOnline ? 'Retry tracking' : 'Retry going online',
                  ),
                ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}
