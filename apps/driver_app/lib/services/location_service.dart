import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';

import 'package:ulendo_models/models/location_data.dart';
import 'package:firebase_database/firebase_database.dart';

/// Service to handle real-time location tracking and Firebase Realtime Database uploads with GeoFire
class LocationService {
  final Future<Position> Function() _getPosition;
  final Future<LocationPermission> Function() _getPermission;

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
  }) : _getPosition = getPosition ?? _readPosition,
       _getPermission = getPermission ?? Geolocator.checkPermission {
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
  Future<void> initialize() async {
    try {
      print('Initializing LocationService...');
      // Check location permissions
      print('Checking location permissions...');
      await _checkLocationPermissions();
      print('Location permissions granted');
    } catch (e) {
      print('LocationService initialization failed: $e');
      throw LocationServiceException(
        'Failed to initialize location service: $e',
      );
    }
  }

  /// Start streaming location data to Firebase
  /// [updateInterval] defines how often location is fetched and uploaded (default: 10 seconds)
  Future<void> startLocationStreaming({
    Duration updateInterval = _defaultUpdateInterval,
  }) async {
    try {
      await initialize();

      // Cancel any existing timer
      _locationUpdateTimer?.cancel();

      // Fetch location immediately on start
      await _fetchAndUploadLocation(failOnError: true);

      // Set up periodic updates
      _locationUpdateTimer = Timer.periodic(updateInterval, (_) async {
        await _fetchAndUploadLocation();
      });
    } catch (e) {
      throw LocationServiceException('Failed to start location streaming: $e');
    }
  }

  /// Fetch current location and upload to Firebase
  Future<void> _fetchAndUploadLocation({bool failOnError = false}) async {
    try {
      final position = await _getPosition();

      final locationData = LocationData(
        driverId: _driverId,
        latitude: position.latitude,
        longitude: position.longitude,
      );

      await _uploadLocationToDatabase(locationData);
      _currentLocation = locationData;
      if (!_locationUpdates.isClosed) _locationUpdates.add(locationData);
    } catch (e) {
      if (failOnError) rethrow;
      // Log error but don't throw - we want periodic updates to continue
      print('Error fetching location: $e');
    }
  }

  /// Stop location streaming
  Future<void> stopLocationStreaming() async {
    try {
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
        'Failed to upload location${target == null ? '' : ' to ${target.path}'}: $e',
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
    return Geolocator.isLocationServiceEnabled();
  }

  /// Check if location permissions are granted
  Future<void> _checkLocationPermissions() async {
    final permission = await _getPermission();
    print('Location permission status: $permission');

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      print('Location permissions denied: $permission');
      throw LocationServiceException(
        'Location permissions are not granted. Please enable location permissions in app settings.',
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
