import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

import '../user_data_form/profile_sign_out_button.dart';
import 'rider_permission_reasons.dart';

/// Explain access before requesting it; riders can always continue without it.
class RiderPermissionSetup extends StatefulWidget {
  const RiderPermissionSetup({super.key, required this.child});
  final Widget child;

  @override
  State<RiderPermissionSetup> createState() => _RiderPermissionSetupState();
}

class _RiderPermissionSetupState extends State<RiderPermissionSetup>
    with WidgetsBindingObserver {
  bool _showHome = false;

  @override
  void initState() {
    super.initState();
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
      context.read<PermissionsBloc>().add(const CheckRiderPermissionsEvent());
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<PermissionsBloc, PermissionsState>(
        builder: (context, state) {
          if (state is PermissionsRiderGranted) _showHome = true;
          if (_showHome) return widget.child;
          final busy =
              state is PermissionsInitial || state is PermissionsLoading;
          return Scaffold(
            appBar: AppBar(
              title: const Text('Set up ride permissions'),
              actions: const [ProfileSignOutButton()],
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(
                      'Choose what to allow',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 16),
                    const RiderPermissionReasons(),
                    const SizedBox(height: 16),
                    const Text(
                      'Both permissions are optional. You can request a ride using manually entered addresses and change permissions later in App settings.',
                    ),
                    if (state is PermissionsSuccess &&
                        state.deniedPermissions.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Text(
                          'Some permissions are not allowed. Try again or enable them in App settings.',
                        ),
                      ),
                    if (state is PermissionsError)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(state.message),
                        ),
                      ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: busy
                          ? null
                          : () => context.read<PermissionsBloc>().add(
                              const RequestRiderPermissionsEvent(),
                            ),
                      child: Text(
                        busy ? 'Checking permissions…' : 'Enable permissions',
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
                      onPressed: () => setState(() => _showHome = true),
                      child: const Text('Continue to Home'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}
