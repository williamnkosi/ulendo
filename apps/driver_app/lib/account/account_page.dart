import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:driver_app/home/widgets/location_tracking_toggle.dart';
import 'package:ulendo_core/auth/auth_bloc.dart';
import 'package:ulendo_core/auth/auth_event.dart';
import 'package:ulendo_core/auth/auth_state.dart';

import 'driver_details_page.dart';

class DriverAccountPage extends StatefulWidget {
  const DriverAccountPage({super.key});

  @override
  State<DriverAccountPage> createState() => _DriverAccountPageState();
}

class _DriverAccountPageState extends State<DriverAccountPage> {
  bool _signingOut = false;

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is AuthFailure && _signingOut) {
          setState(() => _signingOut = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.errorMessage)));
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Account'),
          actions: _signingOut ? [] : const [LocationTrackingToggle()],
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton(
                onPressed: _signingOut
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const DriverDetailsPage(),
                        ),
                      ),
                child: const Text('Driver and vehicle details'),
              ),
              ElevatedButton(
                onPressed: _signingOut
                    ? null
                    : () {
                        setState(() => _signingOut = true);
                        context.read<AuthBloc>().add(SignOutRequested());
                      },
                child: _signingOut
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Text('Signing out…'),
                        ],
                      )
                    : const Text('Sign Out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
