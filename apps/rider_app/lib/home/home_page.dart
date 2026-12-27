import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/theme/tokens/app_radii.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';

import 'ride_location_repository.dart';
import 'ride_request.dart';
import 'rider_home_map_cubit.dart';
import 'rider_permissions_status.dart';

/// Map-first Home screen centered on the rider with quick ride-request entry.
class HomePage extends StatelessWidget {
  const HomePage({super.key, this.locationRepository});

  final RideLocationRepository? locationRepository;

  RideLocationRepository _resolveRepository(BuildContext context) {
    if (locationRepository != null) return locationRepository!;
    try {
      return context.read<RideLocationRepository>();
    } catch (_) {
      return RideLocationRepository();
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = _resolveRepository(context);
    return BlocProvider<RiderHomeMapCubit>(
      create: (_) => RiderHomeMapCubit(repository: repository),
      child: _HomeView(locationRepository: repository),
    );
  }
}

class _HomeView extends StatefulWidget {
  const _HomeView({required this.locationRepository});

  final RideLocationRepository locationRepository;

  @override
  State<_HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<_HomeView> with WidgetsBindingObserver {
  static const _defaultTarget = LatLng(-13.9626, 33.7741);
  static const _defaultZoom = 13.0;
  static const _locatedZoom = 15.5;

  GoogleMapController? _mapController;

  bool _hasLocationPermission(PermissionsState state) => switch (state) {
    PermissionsRiderGranted() => true,
    PermissionsSuccess(:final grantedPermissions) =>
      grantedPermissions.contains(RideSharingPermission.fineLocation) ||
          grantedPermissions.contains(RideSharingPermission.coarseLocation),
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_hasLocationPermission(context.read<PermissionsBloc>().state)) {
      context.read<RiderHomeMapCubit>().loadCurrentLocation();
    }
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
      if (_hasLocationPermission(context.read<PermissionsBloc>().state)) {
        context.read<RiderHomeMapCubit>().loadCurrentLocation();
      }
    }
  }

  void _animateToLocation(Location location) {
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(location.lat, location.lng),
          zoom: _locatedZoom,
        ),
      ),
    );
  }

  void _recenter(BuildContext context) {
    final mapCubit = context.read<RiderHomeMapCubit>();
    final current = mapCubit.currentLocation;
    if (current != null) {
      _animateToLocation(current);
    }
    mapCubit.loadCurrentLocation();
  }

  void _openRideRequest(BuildContext context, {bool autoFocusDropoff = false}) {
    final tripManagementBloc = context.read<TripManagementBloc>();
    final initialPickup = context.read<RiderHomeMapCubit>().currentLocation;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider<TripManagementBloc>.value(
          value: tripManagementBloc,
          child: RideRequestPage(
            initialPickup: initialPickup,
            autoFocusDropoff: autoFocusDropoff,
            locationRepository: widget.locationRepository,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TripManagementBloc, TripManagementState>(
        builder: (context, tripState) {
          if (tripState is TripRequesting || tripState.activeRideId != null) {
            return RideRequestPage(
              locationRepository: widget.locationRepository,
            );
          }
          return MultiBlocListener(
            listeners: [
              BlocListener<PermissionsBloc, PermissionsState>(
                listener: (context, permissionState) {
                  if (_hasLocationPermission(permissionState)) {
                    final mapCubit = context.read<RiderHomeMapCubit>();
                    if (mapCubit.state is RiderHomeMapInitial ||
                        mapCubit.state is RiderHomeMapUnavailable) {
                      mapCubit.loadCurrentLocation();
                    }
                  }
                },
              ),
              BlocListener<RiderHomeMapCubit, RiderHomeMapState>(
                listener: (context, mapState) {
                  if (mapState case RiderHomeMapLocated(:final location)) {
                    _animateToLocation(location);
                  }
                },
              ),
            ],
            child: _buildMapHome(context),
          );
        },
      );

  Widget _buildMapHome(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;

    return Scaffold(
      body: BlocBuilder<PermissionsBloc, PermissionsState>(
        builder: (context, permissionState) {
          final hasLocationPermission = _hasLocationPermission(permissionState);
          return BlocBuilder<RiderHomeMapCubit, RiderHomeMapState>(
            builder: (context, mapState) {
              final located = switch (mapState) {
                RiderHomeMapLocated(:final location) => location,
                _ => null,
              };
              final target = located != null
                  ? LatLng(located.lat, located.lng)
                  : _defaultTarget;
              final markers = located == null
                  ? const <Marker>{}
                  : {
                      Marker(
                        markerId: const MarkerId('rider_pickup'),
                        position: target,
                        infoWindow: InfoWindow(
                          title: 'Pickup',
                          snippet: located.address,
                        ),
                        icon: BitmapDescriptor.defaultMarkerWithHue(
                          BitmapDescriptor.hueGreen,
                        ),
                      ),
                    };

              return Stack(
                children: [
                  Positioned.fill(
                    child: GoogleMap(
                      initialCameraPosition: CameraPosition(
                        target: target,
                        zoom: located != null ? _locatedZoom : _defaultZoom,
                      ),
                      onMapCreated: (controller) => _mapController = controller,
                      myLocationEnabled: hasLocationPermission,
                      myLocationButtonEnabled: false,
                      mapToolbarEnabled: false,
                      zoomControlsEnabled: false,
                      markers: markers,
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsets.all(spacing.m),
                        child: Material(
                          color: theme.colorScheme.surface.withValues(
                            alpha: 0.95,
                          ),
                          elevation: 3,
                          borderRadius: BorderRadius.circular(radii.m),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 230),
                            child: SingleChildScrollView(
                              padding: EdgeInsets.symmetric(
                                vertical: spacing.s,
                              ),
                              child: const RiderPermissionsStatus(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: spacing.m,
                              bottom: spacing.s,
                            ),
                            child: FloatingActionButton.small(
                              heroTag: 'rider_home_recenter',
                              tooltip: 'Center on my location',
                              onPressed: () => _recenter(context),
                              child: const Icon(Icons.my_location),
                            ),
                          ),
                        ),
                        Material(
                          color: theme.colorScheme.surface,
                          elevation: 8,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(radii.l),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: EdgeInsets.all(spacing.m),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _PickupBanner(
                                    mapState: mapState,
                                    onRetry: () => context
                                        .read<RiderHomeMapCubit>()
                                        .loadCurrentLocation(),
                                  ),
                                  SizedBox(height: spacing.s),
                                  InkWell(
                                    key: const Key('home_where_to_button'),
                                    borderRadius: BorderRadius.circular(
                                      radii.m,
                                    ),
                                    onTap: () => _openRideRequest(
                                      context,
                                      autoFocusDropoff: true,
                                    ),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: spacing.m,
                                        vertical: spacing.s + 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme
                                            .colorScheme
                                            .surfaceContainerHighest
                                            .withValues(alpha: 0.5),
                                        borderRadius: BorderRadius.circular(
                                          radii.m,
                                        ),
                                        border: Border.all(
                                          color: theme.dividerColor,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.search,
                                            color: theme.colorScheme.primary,
                                          ),
                                          SizedBox(width: spacing.s),
                                          Expanded(
                                            child: Text(
                                              'Where to?',
                                              style:
                                                  theme.textTheme.titleMedium,
                                            ),
                                          ),
                                          Icon(
                                            Icons.arrow_forward,
                                            size: 18,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: spacing.s),
                                  ElevatedButton(
                                    onPressed: () => _openRideRequest(context),
                                    child: const Text('Request a Ride'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _PickupBanner extends StatelessWidget {
  const _PickupBanner({required this.mapState, required this.onRetry});

  final RiderHomeMapState mapState;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return switch (mapState) {
      RiderHomeMapLocated(:final location) => Row(
        children: [
          Icon(Icons.location_on, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Pickup: ${location.address}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
      RiderHomeMapLoading() => Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Finding your current location…',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
      RiderHomeMapUnavailable(:final message) => Row(
        children: [
          Icon(
            Icons.location_off_outlined,
            size: 18,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
      RiderHomeMapInitial() => Row(
        children: [
          Icon(
            Icons.location_searching,
            size: 18,
            color: theme.colorScheme.onSurface,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Set your pickup and destination',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    };
  }
}
