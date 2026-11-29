import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:rider_app/trip_management_bloc/index.dart';

import 'ride_request.dart';
import 'rider_permissions_status.dart';

/// A placeholder screen for the Home feature/tab.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.resumed) {
      context.read<PermissionsBloc>().add(const CheckRiderPermissionsEvent());
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TripManagementBloc, TripManagementState>(
        builder: (context, state) {
          if (state is TripRequesting || state.activeRideId != null) {
            return const RideRequestPage();
          }
          return _buildHome(context);
        },
      );

  Widget _buildHome(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Home Screen',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    const RiderPermissionsStatus(),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  final tripManagementBloc = context.read<TripManagementBloc>();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BlocProvider<TripManagementBloc>.value(
                        value: tripManagementBloc,
                        child: const RideRequestPage(),
                      ),
                    ),
                  );
                },
                child: const Text('Request a Ride'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
