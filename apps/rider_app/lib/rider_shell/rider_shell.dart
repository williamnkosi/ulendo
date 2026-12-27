import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:rider_app/account/account_page.dart';
import 'package:rider_app/activity/activity_page.dart';
import 'package:rider_app/home/home_page.dart';

import 'rider_profile_gate.dart';
import 'rider_registration_signals.dart';

import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/ulendo_core.dart';

import '../home/ride_location_repository.dart';
import '../user_data_form/rider_profile_repository.dart';
import '../home/rider_permission_setup.dart';

/// The root navigation shell that provides bottom tab navigation.
class RiderShell extends StatefulWidget {
  const RiderShell({super.key, required this.userId, this.email});

  final String userId;
  final String? email;

  @override
  State<RiderShell> createState() => _RiderShellState();
}

class _RiderShellState extends State<RiderShell> {
  int _selectedIndex = 0;

  Widget _generatePage() {
    switch (_selectedIndex) {
      case 0:
        return const HomePage();
      case 1:
        return const ActivityPage();
      case 2:
        return AccountPage(fallbackEmail: widget.email);
    }
    return const HomePage();
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId;

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<UserDataRepository>(
          create: (_) => RiderProfileRepository(),
        ),
        RepositoryProvider<RideHistoryRepository>(
          create: (_) => FirestoreRideHistoryRepository(),
        ),
        RepositoryProvider<RideLocationRepository>(
          create: (_) => RideLocationRepository(),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<UserDataBloc>(
            create: (context) {
              final bloc = UserDataBloc(
                userDataRepository: context.read<UserDataRepository>(),
              );
              bloc.add(UserDataLoaded(uid));
              return bloc;
            },
          ),
          BlocProvider<RideHistoryCubit>(
            create: (context) => RideHistoryCubit(
              repository: context.read<RideHistoryRepository>(),
              role: RideHistoryRole.rider,
            )..watch(uid),
          ),
          BlocProvider<PermissionsBloc>(
            create: (context) =>
                PermissionsBloc()..add(const CheckRiderPermissionsEvent()),
          ),
          BlocProvider<TripManagementBloc>(
            lazy: false,
            create: (context) =>
                TripManagementBloc(repository: TripManagementRepositoryImpl()),
          ),
        ],
        child: RiderRegistrationPermissionListener(
          onRetry: () =>
              RepositoryProvider.of<RiderDeviceRegistration?>(context)?.retry(),
          child: RiderProfileGate(
            userId: uid,
            email: widget.email,
            child: RiderPermissionSetup(
              child: Scaffold(
                body: _generatePage(),
                bottomNavigationBar: BottomNavigationBar(
                  currentIndex: _selectedIndex,
                  onTap: (value) => setState(() => _selectedIndex = value),
                  items: const [
                    BottomNavigationBarItem(
                      icon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.local_activity_rounded),
                      label: 'Activity',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.account_circle),
                      label: 'Account',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
