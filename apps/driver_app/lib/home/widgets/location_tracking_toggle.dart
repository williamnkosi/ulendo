import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';

import 'driver_readiness_panel.dart';

/// Shows acknowledged availability and progress while an update is pending.
class LocationTrackingToggle extends StatelessWidget {
  const LocationTrackingToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RideManagementBloc, RideManagementState>(
      listener: (context, state) {
        if (state is RideManagementError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.message), backgroundColor: Colors.red),
          );
        }
      },
      builder: (context, state) {
        final bloc = context.read<RideManagementBloc>();
        final isOnline = bloc.isOnline;
        final loading = state is AvailabilityChanging;
        final label = state is AvailabilityChanging
            ? (state.goingOnline ? 'Going online…' : 'Going offline…')
            : (isOnline ? 'Online' : 'Offline');
        final color = loading
            ? Theme.of(context).colorScheme.primary
            : (isOnline ? Colors.green : Colors.grey);
        final enabled =
            !loading &&
            bloc.canChangeAvailability &&
            (isOnline || DriverOnlineReadiness.of(context)?.allowed == true);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            child: Semantics(
              button: true,
              enabled: enabled,
              liveRegion: true,
              label: label,
              child: Tooltip(
                message: loading
                    ? label
                    : (isOnline ? 'Go offline' : 'Go online'),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: !enabled
                        ? null
                        : () => bloc.add(
                            isOnline
                                ? const GoOfflineEvent()
                                : const GoOnlineEvent(),
                          ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 150),
                            child: loading
                                ? SizedBox(
                                    key: const ValueKey('availability-loading'),
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: color,
                                    ),
                                  )
                                : Icon(
                                    isOnline
                                        ? Icons.location_on
                                        : Icons.location_off,
                                    key: ValueKey(isOnline),
                                    color: color,
                                    size: 18,
                                  ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
