import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:rider_app/account/account_page.dart';
import 'package:rider_app/activity/activity_page.dart';
import 'package:rider_app/home/home_page.dart';
import 'package:rider_app/notifications/rider_notification_banner.dart';
import 'package:rider_app/notifications/rider_notification_cubit.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';

import '../home/ride_location_repository.dart';
import '../home/rider_permission_setup.dart';
import '../user_data_form/rider_profile_repository.dart';
import 'rider_profile_gate.dart';
import 'rider_registration_signals.dart';

/// The root navigation shell that provides bottom tab navigation.
class RiderShell extends StatefulWidget {
  const RiderShell({
    super.key,
    required this.userId,
    this.email,
    this.fcmService,
    this.currentUid,
    this.userDataRepository,
    this.rideHistoryRepository,
    this.locationRepository,
    this.tripManagementRepository,
    this.permissionsService,
  });

  final String userId;
  final String? email;
  final FCMService? fcmService;
  final String? Function()? currentUid;
  final UserDataRepository? userDataRepository;
  final RideHistoryRepository? rideHistoryRepository;
  final RideLocationRepository? locationRepository;
  final TripManagementRepository? tripManagementRepository;
  final PermissionsService? permissionsService;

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

  void _routeToActiveTrip(BuildContext context, RiderRideAlert alert) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (_selectedIndex != 0) {
      setState(() => _selectedIndex = 0);
    }
    context.read<TripManagementBloc>().add(
      FocusRideFromNotificationEvent(alert.rideId),
    );
    context.read<RiderNotificationCubit>().consumeRoute();
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId;
    final spacing =
        Theme.of(context).extension<AppSpacing>() ?? defaultAppSpacing;

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<UserDataRepository>(
          create: (_) => widget.userDataRepository ?? RiderProfileRepository(),
        ),
        RepositoryProvider<RideHistoryRepository>(
          create: (_) =>
              widget.rideHistoryRepository ?? FirestoreRideHistoryRepository(),
        ),
        RepositoryProvider<RideLocationRepository>(
          create: (_) => widget.locationRepository ?? RideLocationRepository(),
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
                PermissionsBloc(permissionsService: widget.permissionsService)
                  ..add(const CheckRiderPermissionsEvent()),
          ),
          BlocProvider<TripManagementBloc>(
            lazy: false,
            create: (context) => TripManagementBloc(
              repository:
                  widget.tripManagementRepository ??
                  TripManagementRepositoryImpl(),
            ),
          ),
          BlocProvider<RiderNotificationCubit>(
            lazy: false,
            create: (_) => RiderNotificationCubit(
              fcmService: widget.fcmService ?? FCMService(),
              expectedUid: uid,
              currentUid:
                  widget.currentUid ??
                  () => FirebaseAuth.instance.currentUser?.uid,
              disposeService: widget.fcmService == null,
            )..start(),
          ),
        ],
        child: RiderRegistrationPermissionListener(
          onRetry: () =>
              RepositoryProvider.of<RiderDeviceRegistration?>(context)?.retry(),
          child: BlocListener<RiderNotificationCubit, RiderNotificationState>(
            listener: (context, state) {
              if (state case RiderNotificationRouteToTrip(:final alert)) {
                _routeToActiveTrip(context, alert);
              }
            },
            child: Stack(
              children: [
                RiderProfileGate(
                  userId: uid,
                  email: widget.email,
                  child: RiderPermissionSetup(
                    child: Scaffold(
                      body: _generatePage(),
                      bottomNavigationBar: BottomNavigationBar(
                        currentIndex: _selectedIndex,
                        onTap: (value) =>
                            setState(() => _selectedIndex = value),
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
                BlocBuilder<RiderNotificationCubit, RiderNotificationState>(
                  builder: (context, notificationState) {
                    if (notificationState case RiderNotificationForegroundAlert(
                      :final alert,
                    )) {
                      return Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: EdgeInsets.all(spacing.m),
                            child: RiderNotificationBanner(
                              alert: alert,
                              onTap: () => context
                                  .read<RiderNotificationCubit>()
                                  .tapForegroundAlert(),
                              onDismiss: () => context
                                  .read<RiderNotificationCubit>()
                                  .dismissAlert(),
                            ),
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
