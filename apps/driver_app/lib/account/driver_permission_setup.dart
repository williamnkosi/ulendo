import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';

bool driverAccessGranted(PermissionsState state) =>
    state is PermissionsDriverGranted ||
    (state is PermissionsSuccess &&
        PermissionsService.driverPermissions.every(
          state.grantedPermissions.contains,
        ));

bool driverAlertsGranted(PermissionsState state) =>
    state is PermissionsDriverGranted ||
    (state is PermissionsSuccess &&
        state.grantedPermissions.contains(RideSharingPermission.notifications));

class DriverPermissionSetup extends StatefulWidget {
  const DriverPermissionSetup({
    super.key,
    required this.child,
    this.recoveringRide = false,
  });
  final Widget child;
  final bool recoveringRide;
  @override
  State<DriverPermissionSetup> createState() => _DriverPermissionSetupState();
}

class _DriverPermissionSetupState extends State<DriverPermissionSetup>
    with WidgetsBindingObserver {
  late bool _showHome;
  @override
  void initState() {
    super.initState();
    _showHome = widget.recoveringRide;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_showHome) {
      context.read<PermissionsBloc>().add(const CheckDriverPermissionsEvent());
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<PermissionsBloc, PermissionsState>(
        builder: (context, state) {
          if (driverAccessGranted(state)) _showHome = true;
          if (_showHome) return widget.child;
          final busy = state is PermissionsLoading;
          return Scaffold(
            appBar: AppBar(title: const Text('Set up driving permissions')),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(
                      'Stay connected on the road',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 16),
                    const ListTile(
                      leading: Icon(Icons.location_on_outlined),
                      title: Text('Precise location'),
                      subtitle: Text(
                        'Find nearby rides and share your position while online or on a trip.',
                      ),
                    ),
                    const ListTile(
                      leading: Icon(Icons.my_location),
                      title: Text('Background location'),
                      subtitle: Text(
                        'Keep trip tracking working while the app is in the background. Select “Allow all the time” in Settings if needed.',
                      ),
                    ),
                    const ListTile(
                      leading: Icon(Icons.notifications_outlined),
                      title: Text('Notifications'),
                      subtitle: Text(
                        'Receive ride offers and important trip updates.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'You can explore Home without granting access. Enable these permissions before going online.',
                    ),
                    if (state is PermissionsSuccess &&
                        state.deniedPermissions.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Text(
                          'Some permissions are missing. Retry or enable them in App settings.',
                        ),
                      ),
                    if (state is PermissionsError) Text(state.message),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: busy || state is PermissionsInitial
                          ? null
                          : () => context.read<PermissionsBloc>().add(
                              const RequestDriverPermissionsEvent(),
                            ),
                      child: Text(
                        busy
                            ? 'Requesting permissions…'
                            : state is PermissionsInitial
                            ? 'Checking permissions…'
                            : 'Enable permissions',
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => context.read<PermissionsBloc>().add(
                              const OpenAppSettingsEvent(),
                            ),
                      child: const Text('App settings'),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() => _showHome = true),
                      child: const Text('Continue to Home'),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => context.read<AuthBloc>().add(
                              const SignOutRequested(),
                            ),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}
