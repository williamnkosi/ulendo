import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';

import 'package:ulendo_models/models/location_data.dart';
import 'package:firebase_database/firebase_database.dart';

/// Service to handle real-time location tracking and Firebase Realtime Database uploads with GeoFire
class LocationService {
  final Future<Position> Function() _getPosition;
  final Future<LocationPermission> Function() _getPermission;
  final Future<bool> Function() _serviceEnabled;
  Future<void>? _fetching;
  int _generation = 0;

  late final String _driverId;
  late final FirebaseDatabase _database;
  late final DatabaseReference _driverRef;
  final _locationUpdates = StreamController<LocationData>.broadcast();

  // Timer for periodic location updates
  Timer? _locationUpdateTimer;
  LocationData? _currentLocation;

  /// Most recent GPS fix whose upload completed successfully.
  LocationData? get currentLocation => _currentLocation;

  // Configuration
  static const Duration _defaultUpdateInterval = Duration(seconds: 10);

  LocationService({
    FirebaseDatabase? database,
    String? driverId,
    Future<Position> Function()? getPosition,
    Future<LocationPermission> Function()? getPermission,
    Future<bool> Function()? serviceEnabled,
  }) : _getPosition = getPosition ?? _readPosition,
       _getPermission = getPermission ?? Geolocator.checkPermission,
       _serviceEnabled = serviceEnabled ?? Geolocator.isLocationServiceEnabled {
    _driverId = driverId ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    if (_driverId.isEmpty) {
      throw LocationServiceException('Driver not authenticated');
    }
    _database = database ?? FirebaseDatabase.instance;
    _driverRef = _database.ref('drivers/$_driverId');
  }

  static Future<Position> _readPosition() => Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );

  /// Initialize location service
  Future<void> initialize() => _checkLocationPermissions();

  /// Start streaming location data to Firebase
  /// [updateInterval] defines how often location is fetched and uploaded (default: 10 seconds)
  Future<void> startLocationStreaming({
    Duration updateInterval = _defaultUpdateInterval,
  }) async {
    final generation = ++_generation;
    _locationUpdateTimer?.cancel();
    _locationUpdateTimer = null;
    try {
      try {
        await _fetching;
      } catch (_) {}
      if (generation != _generation) return;
      await initialize();

      // Fetch location immediately on start
      await _fetchAndUploadLocation(failOnError: true);
      if (generation != _generation) return;

      // Set up periodic updates
      _locationUpdateTimer = Timer.periodic(updateInterval, (_) async {
        await _fetchAndUploadLocation();
      });
    } catch (e) {
      if (e is LocationServiceException) rethrow;
      throw LocationServiceException(
        'Unable to start tracking. Check location settings and retry.',
      );
    }
  }

  /// Fetch current location and upload to Firebase
  Future<void> _fetchAndUploadLocation({bool failOnError = false}) async {
    if (_fetching != null) return;
    final generation = _generation;
    final task = _fetchLocation(generation);
    _fetching = task;
    try {
      await task;
    } catch (error) {
      if (generation != _generation) return;
      final issue = error is LocationServiceException
          ? error
          : LocationServiceException(
              'Unable to get your location. Check GPS and try again.',
            );
      if (!_locationUpdates.isClosed) _locationUpdates.addError(issue);
      if (failOnError) throw issue;
    } finally {
      if (identical(_fetching, task)) _fetching = null;
    }
  }

  Future<void> _fetchLocation(int generation) async {
    await _checkLocationPermissions();
    if (!await _serviceEnabled()) {
      throw LocationServiceException('GPS is off. Turn on location services.');
    }
    final position = await _getPosition().timeout(const Duration(seconds: 10));
    if (generation != _generation) return;
    final location = LocationData(
      driverId: _driverId,
      latitude: position.latitude,
      longitude: position.longitude,
    );
    await _uploadLocationToDatabase(location).timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw LocationServiceException(
        'Location updates are not reaching the server. Check your connection.',
      ),
    );
    if (generation != _generation) return;
    _currentLocation = location;
    if (!_locationUpdates.isClosed) _locationUpdates.add(location);
  }

  /// Stop location streaming
  Future<void> stopLocationStreaming() async {
    try {
      _generation++;
      // Cancel the timer
      _locationUpdateTimer?.cancel();
      _locationUpdateTimer = null;

      print('Location streaming stopped');
    } catch (e) {
      throw LocationServiceException('Failed to stop location streaming: $e');
    }
  }

  /// Upload location data to Firebase Realtime Database
  /// Availability, ride pointers, and notification tokens are not changed.
  Future<void> _uploadLocationToDatabase(LocationData locationData) async {
    DatabaseReference? target;
    try {
      final pointer = await _driverRef.child('activeRideId').get();
      final rideId = pointer.value;
      if (rideId != null &&
          (rideId is! String ||
              !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(rideId))) {
        throw LocationServiceException('Invalid active ride ID');
      }
      target = rideId == null
          ? _driverRef.child('location')
          : _database.ref('active_rides/$rideId/driverLocation');
      final updateData = {
        'latitude': locationData.latitude,
        'longitude': locationData.longitude,
        'updatedAt': ServerValue.timestamp,
      };

      await target.update(updateData);

      print('Location uploaded successfully to ${target.path}');
    } catch (e) {
      throw LocationServiceException(
        'Location updates are not reaching the server. Check your connection.',
      );
    }
  }

  /// Check if location streaming is active
  bool isStreaming() => _locationUpdateTimer?.isActive ?? false;

  /// Get current location (one-time fetch)
  Future<LocationData> getCurrentLocation() async {
    try {
      final position = await _getPosition();

      return LocationData(
        driverId: _driverId,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (e) {
      throw LocationServiceException('Failed to get current location: $e');
    }
  }

  /// Check if location services are enabled
  Future<bool> isLocationServiceEnabled() async {
    return _serviceEnabled();
  }

  /// Check if location permissions are granted
  Future<void> _checkLocationPermissions() async {
    final permission = await _getPermission();
    print('Location permission status: $permission');

    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      print('Location permissions denied: $permission');
      throw LocationServiceException(
        'Location permission is off. Enable it in App settings.',
      );
    }
  }

  /// Get driver's location history from Firebase
  Future<List<LocationData>> getLocationHistory({int limit = 100}) async {
    try {
      // Fetch driver's current metadata
      final snapshot = await _driverRef.child('location').get();

      if (!snapshot.exists) {
        return [];
      }

      // Return current location as single-item history
      final data = snapshot.value as Map<dynamic, dynamic>;
      return [
        LocationData(
          driverId: _driverId,
          latitude: (data['latitude'] as num?)?.toDouble() ?? 0.0,
          longitude: (data['longitude'] as num?)?.toDouble() ?? 0.0,
        ),
      ];
    } catch (e) {
      throw LocationServiceException('Failed to fetch location history: $e');
    }
  }

  /// GPS updates remain available locally regardless of the publication path.
  Stream<LocationData> listenToLocationUpdates() => _locationUpdates.stream;

  /// Update the location update interval while streaming
  Future<void> updateStreamInterval(Duration newInterval) async {
    if (isStreaming()) {
      await stopLocationStreaming();
      await startLocationStreaming(updateInterval: newInterval);
    }
  }

  /// Cleanup resources
  Future<void> dispose() async {
    await stopLocationStreaming();
    await _locationUpdates.close();
  }
}

/// Custom exception for location service errors
class LocationServiceException implements Exception {
  final String message;

  LocationServiceException(this.message);

  @override
  String toString() => 'LocationServiceException: $message';
}
