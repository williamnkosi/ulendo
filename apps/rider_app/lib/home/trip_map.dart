import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

/// Uses the shared ride snapshot; it does not request the rider's GPS location.
class TripMap extends StatefulWidget {
  const TripMap({required this.trip, this.clock = DateTime.now, super.key});

  final ActiveTrip trip;
  final DateTime Function() clock;

  @override
  State<TripMap> createState() => _TripMapState();
}

class _TripMapState extends State<TripMap> with WidgetsBindingObserver {
  GoogleMapController? _controller;
  Timer? _expiryTimer;

  bool get _trackingDriver =>
      widget.trip.driverId != null &&
      [
        RideStatus.offered,
        RideStatus.accepted,
        RideStatus.arrived,
        RideStatus.inProgress,
      ].contains(widget.trip.status);

  DriverLocation? get _freshDriver {
    final sample = widget.trip.driverLocation;
    return _trackingDriver && sample?.isRecentAt(widget.clock()) == true
        ? sample
        : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final sample = _freshDriver;
    if (sample == null) return;
    final remaining =
        sample.updatedAt +
        DriverLocation.maxAge.inMilliseconds +
        1 -
        widget.clock().millisecondsSinceEpoch;
    _expiryTimer = Timer(
      Duration(milliseconds: remaining > 0 ? remaining : 0),
      () {
        if (!mounted) return;
        setState(() {});
        _scheduleExpiry();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _scheduleExpiry();
    }
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  LatLng get _focus {
    final driver = _freshDriver;
    return driver == null
        ? LatLng(widget.trip.pickup.lat, widget.trip.pickup.lng)
        : LatLng(driver.latitude, driver.longitude);
  }

  @override
  void didUpdateWidget(covariant TripMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleExpiry();
    if (oldWidget.trip.driverLocation != widget.trip.driverLocation ||
        oldWidget.trip.rideId != widget.trip.rideId) {
      _controller?.animateCamera(CameraUpdate.newLatLng(_focus));
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final driver = _freshDriver;
    return Column(
      children: [
        Expanded(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(target: _focus, zoom: 14),
            onMapCreated: (controller) => _controller = controller,
            myLocationButtonEnabled: false,
            mapToolbarEnabled: false,
            markers: {
              Marker(
                markerId: const MarkerId('pickup'),
                position: LatLng(trip.pickup.lat, trip.pickup.lng),
                infoWindow: InfoWindow(
                  title: 'Pickup',
                  snippet: trip.pickup.address,
                ),
                icon: BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueGreen,
                ),
              ),
              Marker(
                markerId: const MarkerId('destination'),
                position: LatLng(trip.dropoff.lat, trip.dropoff.lng),
                infoWindow: InfoWindow(
                  title: 'Destination',
                  snippet: trip.dropoff.address,
                ),
              ),
              if (driver != null)
                Marker(
                  markerId: const MarkerId('driver'),
                  position: LatLng(driver.latitude, driver.longitude),
                  infoWindow: const InfoWindow(title: 'Your driver'),
                  icon: BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueBlue,
                  ),
                ),
            },
          ),
        ),
        if (_trackingDriver && driver == null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                trip.driverLocation == null
                    ? 'Waiting for your driver’s location…'
                    : 'Location temporarily unavailable. Waiting for a fresh update.',
              ),
            ),
          ),
      ],
    );
  }
}
