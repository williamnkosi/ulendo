import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';

import 'rider_permission_reasons.dart';

/// Permission recovery is optional; manual address entry remains available.
class RiderPermissionsStatus extends StatelessWidget {
  const RiderPermissionsStatus({super.key});

  String _name(RideSharingPermission permission) => switch (permission) {
    RideSharingPermission.fineLocation ||
    RideSharingPermission.coarseLocation => 'Location',
    RideSharingPermission.notifications => 'Notifications',
    RideSharingPermission.backgroundLocation => 'Background location',
    RideSharingPermission.camera => 'Camera',
  };

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<PermissionsBloc, PermissionsState>(
        builder: (context, state) {
          final (message, recover, checking) = switch (state) {
            PermissionsLoading() => ('Checking permissions…', false, true),
            PermissionsRiderGranted() => (
              'Location and notifications are allowed.',
              false,
              false,
            ),
            PermissionsSuccess(
              :final grantedPermissions,
              :final deniedPermissions,
            ) =>
              (
                [
                  for (final permission in grantedPermissions)
                    '${_name(permission)}: allowed',
                  for (final permission in deniedPermissions)
                    '${_name(permission)}: not allowed',
                ].join('\n'),
                deniedPermissions.isNotEmpty,
                false,
              ),
            PermissionsError(:final message) => (message, true, false),
            _ => ('Permissions have not been checked.', true, false),
          };
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (checking) const CircularProgressIndicator(),
                Semantics(
                  liveRegion: true,
                  child: Text(message, textAlign: TextAlign.center),
                ),
                if (recover) ...[
                  const SizedBox(height: 12),
                  const RiderPermissionReasons(),
                  const Text(
                    'You can still request a ride by entering your pickup and destination.',
                    textAlign: TextAlign.center,
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => context.read<PermissionsBloc>().add(
                          const RequestRiderPermissionsEvent(),
                        ),
                        child: const Text('Enable permissions'),
                      ),
                      TextButton(
                        onPressed: () => context.read<PermissionsBloc>().add(
                          const OpenAppSettingsEvent(),
                        ),
                        child: const Text('Settings'),
                      ),
                      TextButton(
                        onPressed: () => context.read<PermissionsBloc>().add(
                          const CheckRiderPermissionsEvent(),
                        ),
                        child: const Text('Check permissions'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
}
