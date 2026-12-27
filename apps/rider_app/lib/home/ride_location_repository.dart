import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    show Prediction;
import 'package:http/http.dart' as http;
import 'package:ulendo_models/ulendo_models.dart';

/// Categorizes rider GPS lookup failures for user-safe recovery UI.
enum RiderLocationFailureReason {
  permissionDenied,
  serviceDisabled,
  unavailable,
}

/// Typed failure thrown when device location cannot be resolved.
class RiderLocationException implements Exception {
  const RiderLocationException(this.reason, this.message);

  final RiderLocationFailureReason reason;
  final String message;

  @override
  String toString() => 'RiderLocationException($reason): $message';
}

typedef RiderCoordinates = ({double lat, double lng});

/// Converts Places lookup results and device GPS fixes into validated locations.
class RideLocationRepository {
  RideLocationRepository({
    Future<bool> Function()? isLocationServiceEnabled,
    Future<LocationPermission> Function()? checkPermission,
    Future<Position> Function()? getCurrentPosition,
    Stream<Position> Function()? getPositionStream,
    Future<String?> Function(double lat, double lng)? reverseGeocode,
    this._httpClient,
    this._apiKey,
    this._positionTimeout = const Duration(seconds: 10),
    this._geocodeTimeout = const Duration(seconds: 8),
  }) : _isLocationServiceEnabled =
           isLocationServiceEnabled ?? Geolocator.isLocationServiceEnabled,
       _checkPermission = checkPermission ?? Geolocator.checkPermission,
       _getCurrentPosition = getCurrentPosition ?? _defaultGetCurrentPosition,
       _getPositionStream = getPositionStream ?? _defaultGetPositionStream,
       _reverseGeocodeOverride = reverseGeocode;

  final Future<bool> Function() _isLocationServiceEnabled;
  final Future<LocationPermission> Function() _checkPermission;
  final Future<Position> Function() _getCurrentPosition;
  final Stream<Position> Function() _getPositionStream;
  final Future<String?> Function(double lat, double lng)?
  _reverseGeocodeOverride;
  final http.Client? _httpClient;
  final String? _apiKey;
  final Duration _positionTimeout;
  final Duration _geocodeTimeout;

  static Future<Position> _defaultGetCurrentPosition() =>
      Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

  static Stream<Position> _defaultGetPositionStream() =>
      Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 25,
        ),
      );

  static bool isValidCoordinates(double? lat, double? lng) =>
      lat != null &&
      lng != null &&
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;

  static bool isValidLocation(Location location) =>
      isValidCoordinates(location.lat, location.lng) &&
      location.address.trim().isNotEmpty;

  static String formatFallbackAddress(double lat, double lng) =>
      'Current location (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';

  Location resolve(Prediction prediction) {
    final lat = double.tryParse(prediction.lat ?? '');
    final lng = double.tryParse(prediction.lng ?? '');
    final address = prediction.description;
    if (!isValidCoordinates(lat, lng) ||
        address == null ||
        address.trim().isEmpty) {
      throw const FormatException('Invalid location');
    }
    return Location(lat: lat!, lng: lng!, address: address);
  }

  /// Resolves the device's current GPS position and reverse-geocoded address.
  Future<Location> resolveCurrentLocation() async {
    final bool serviceEnabled;
    try {
      serviceEnabled = await _isLocationServiceEnabled();
    } catch (_) {
      throw const RiderLocationException(
        RiderLocationFailureReason.unavailable,
        'Unable to get your current location. Please try again or enter it manually.',
      );
    }
    if (!serviceEnabled) {
      throw const RiderLocationException(
        RiderLocationFailureReason.serviceDisabled,
        'Location services are off. Turn on GPS or enter your pickup manually.',
      );
    }

    final LocationPermission permission;
    try {
      permission = await _checkPermission();
    } catch (_) {
      throw const RiderLocationException(
        RiderLocationFailureReason.unavailable,
        'Unable to get your current location. Please try again or enter it manually.',
      );
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const RiderLocationException(
        RiderLocationFailureReason.permissionDenied,
        'Location permission is off. Enable location access or enter your pickup manually.',
      );
    }

    final Position position;
    try {
      position = await _getCurrentPosition().timeout(_positionTimeout);
    } on RiderLocationException {
      rethrow;
    } on PermissionDeniedException {
      throw const RiderLocationException(
        RiderLocationFailureReason.permissionDenied,
        'Location permission is off. Enable location access or enter your pickup manually.',
      );
    } on LocationServiceDisabledException {
      throw const RiderLocationException(
        RiderLocationFailureReason.serviceDisabled,
        'Location services are off. Turn on GPS or enter your pickup manually.',
      );
    } catch (_) {
      throw const RiderLocationException(
        RiderLocationFailureReason.unavailable,
        'Unable to get your current location. Please try again or enter it manually.',
      );
    }

    if (!isValidCoordinates(position.latitude, position.longitude)) {
      throw const RiderLocationException(
        RiderLocationFailureReason.unavailable,
        'Unable to get your current location. Please try again or enter it manually.',
      );
    }

    final address = await resolveAddress(position.latitude, position.longitude);
    return Location(
      lat: position.latitude,
      lng: position.longitude,
      address: address,
    );
  }

  /// Reverse-geocodes valid coordinates with a readable coordinate fallback.
  Future<String> resolveAddress(double lat, double lng) async {
    if (!isValidCoordinates(lat, lng)) {
      throw const FormatException('Invalid coordinates');
    }
    String? resolved;
    try {
      final lookup = _reverseGeocodeOverride ?? _defaultReverseGeocode;
      resolved = await lookup(lat, lng);
    } catch (_) {
      resolved = null;
    }
    final trimmed = resolved?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : formatFallbackAddress(lat, lng);
  }

  /// Streams validated rider coordinates for live map updates.
  Stream<RiderCoordinates> watchCoordinates() => _getPositionStream()
      .where(
        (position) => isValidCoordinates(position.latitude, position.longitude),
      )
      .map((position) => (lat: position.latitude, lng: position.longitude));

  String _resolveApiKey() {
    if (_apiKey != null) return _apiKey.trim();
    if (!dotenv.isInitialized) return '';
    return (dotenv.env['GOOGLE_PLACES_API_KEY'] ??
            dotenv.env['MAPS_API_KEY'] ??
            '')
        .trim();
  }

  Future<String?> _defaultReverseGeocode(double lat, double lng) async {
    final apiKey = _resolveApiKey();
    if (apiKey.isEmpty) return null;

    final uri = Uri.https('maps.googleapis.com', '/maps/api/geocode/json', {
      'latlng': '$lat,$lng',
      'key': apiKey,
    });

    final client = _httpClient ?? http.Client();
    final ownsClient = _httpClient == null;
    try {
      final response = await client.get(uri).timeout(_geocodeTimeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['status'] != 'OK') return null;
      final results = decoded['results'];
      if (results is! List) return null;
      for (final item in results) {
        if (item is Map<String, dynamic>) {
          final formatted = item['formatted_address'];
          if (formatted is String && formatted.trim().isNotEmpty) {
            return formatted.trim();
          }
        }
      }
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }
}
