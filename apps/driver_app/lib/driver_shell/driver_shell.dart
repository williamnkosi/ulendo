import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:logger/logger.dart';
import 'package:driver_app/account/account_page.dart';
import 'package:driver_app/earnings/earnings_page.dart';
import 'package:driver_app/home/home_page.dart';
import 'package:driver_app/notifications/bloc/notification_hub_bloc.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/rides/ride_details_page.dart';
import 'package:driver_app/rides/widgets/driver_recovery_panel.dart';
import 'package:driver_app/services/location_service.dart';
import 'package:driver_app/services/polyline_service.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/messaging/messaging.dart';
import 'package:ulendo_core/ulendo_core.dart'
    show
        FirestoreRideHistoryRepository,
        RideHistoryCubit,
        RideHistoryRepository,
        RideHistoryRole;

import '../account/driver_permission_setup.dart';
import '../home/widgets/driver_readiness_panel.dart';
import '../home/driver_gps_cubit.dart';
import '../services/driver_gps_repository.dart';

final _logger = Logger(
  printer: PrefixPrinter(
    PrettyPrinter(methodCount: 0),
    info: '[DriverShell]',
    debug: '[DriverShell]',
    warning: '[DriverShell]',
    error: '[DriverShell]',
  ),
);

/// The root navigation shell that provides bottom tab navigation.
class DriverShell extends StatefulWidget {
  const DriverShell({super.key, this.enrolled = true});
  final bool enrolled;

  @override
  State<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends State<DriverShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  MaterialPageRoute<void>? _offerRoute;
  late NotificationHubBloc _notificationHubBloc;
  late final DriverGpsCubit _gps;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _gps.refresh();
      _startAlerts(context.read<PermissionsBloc>().state);
    }
  }

  void _startAlerts(PermissionsState state) {
    _notificationHubBloc.add(
      InitializeNotificationHubEvent(
        driverId: FirebaseAuth.instance.currentUser?.uid ?? '',
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _gps = DriverGpsCubit(DriverGpsRepository())..start();
    WidgetsBinding.instance.addObserver(this);
    _logger.d('_DriverShellState.initState() called');
    // Create the bloc ONCE in initState, not in build()
    final userId = FirebaseAuth.instance.currentUser?.uid;
    _logger.d('Creating NotificationHubBloc with userId: $userId');
    _notificationHubBloc = NotificationHubBloc(
      fcmService: FCMService(),
      registration: context.read<DeviceRegistration>(),
      currentUid: () => FirebaseAuth.instance.currentUser?.uid,
    );
    _logger.d('Checking permission before initializing notifications');
    _startAlerts(context.read<PermissionsBloc>().state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gps.close();
    _logger.d('Disposing NotificationHubBloc');
    _notificationHubBloc.close();
    super.dispose();
  }

  Widget _generatePage() {
    switch (_selectedIndex) {
      case 0:
        return const DriverHomePage();
      case 1:
        return const DriverEarningsPage();
      case 2:
        return const DriverAccountPage();
    }
    return const DriverHomePage();
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    return RepositoryProvider<RideHistoryRepository>(
      create: (_) => FirestoreRideHistoryRepository(),
      child: MultiBlocProvider(
        providers: [
          BlocProvider<DriverGpsCubit>.value(value: _gps),
          BlocProvider<NotificationHubBloc>.value(value: _notificationHubBloc),
          BlocProvider<RideHistoryCubit>(
            create: (context) {
              final cubit = RideHistoryCubit(
                repository: context.read<RideHistoryRepository>(),
                role: RideHistoryRole.driver,
              );
              if (currentUid != null && currentUid.isNotEmpty) {
                cubit.watch(currentUid);
              }
              return cubit;
            },
          ),
          BlocProvider<RideManagementBloc>(
            create: (context) {
              _logger.d('Creating RideManagementBloc');
              return RideManagementBloc(
                locationService: LocationService(),
                polylineService: PolylineService(),
                rideManagementService: context.read<RideManagementService>(),
                canGoOnline: () async {
                  await _gps.refresh();
                  return widget.enrolled &&
                      _gps.state is DriverGpsAvailable &&
                      driverAccessGranted(
                        context.read<PermissionsBloc>().state,
                      ) &&
                      driverAlertsConnected(_notificationHubBloc.state);
                },
              );
            },
          ),
        ],
        child: BlocListener<PermissionsBloc, PermissionsState>(
          listener: (_, state) => _startAlerts(state),
          child: BlocBuilder<PermissionsBloc, PermissionsState>(
            builder: (context, permissions) =>
                BlocBuilder<NotificationHubBloc, NotificationHubState>(
                  builder: (context, alerts) =>
                      BlocBuilder<DriverGpsCubit, DriverGpsState>(
                        builder: (context, gps) => DriverOnlineReadiness(
                          driverId:
                              FirebaseAuth.instance.currentUser?.uid ?? '',
                          allowed:
                              widget.enrolled &&
                              gps is DriverGpsAvailable &&
                              driverAccessGranted(permissions) &&
                              driverAlertsConnected(alerts),
                          enrolled: widget.enrolled,
                          child:
                              BlocListener<
                                RideManagementBloc,
                                RideManagementState
                              >(
                                listener: (context, state) {
                                  if (state is! RideOffered) {
                                    final route = _offerRoute;
                                    _offerRoute = null;
                                    if (route != null && route.isActive) {
                                      Navigator.of(context).removeRoute(route);
                                    }
                                    return;
                                  }
                                  if (_offerRoute != null) return;
                                  final bloc = context
                                      .read<RideManagementBloc>();
                                  final route = MaterialPageRoute<void>(
                                    builder: (_) => MultiBlocProvider(
                                      providers: [
                                        BlocProvider<RideManagementBloc>.value(
                                          value: bloc,
                                        ),
                                        BlocProvider<PermissionsBloc>.value(
                                          value: context
                                              .read<PermissionsBloc>(),
                                        ),
                                      ],
                                      child: const RideDetailsPage(),
                                    ),
                                  );
                                  _offerRoute = route;
                                  Navigator.of(context)
                                      .push(route)
                                      .whenComplete(() {
                                        if (identical(_offerRoute, route)) {
                                          _offerRoute = null;
                                        }
                                      });
                                },
                                child: Scaffold(
                                  body: Column(
                                    children: [
                                      const DriverRecoveryPanel(),
                                      Expanded(child: _generatePage()),
                                    ],
                                  ),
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
                                        icon: Icon(Icons.attach_money),
                                        label: 'Earnings',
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
          ),
        ),
      ),
    );
  }
}
