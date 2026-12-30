import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

const double metersToYardsFactor = 1.09361;

class GpsCoordinate {
  final double latitude;
  final double longitude;

  const GpsCoordinate({required this.latitude, required this.longitude});
}

enum LocationErrorType {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
}

class LocationException implements Exception {
  final String message;
  final LocationErrorType type;

  const LocationException(this.message, {required this.type});

  @override
  String toString() => 'LocationException($type): $message';
}

class LocationService {
  const LocationService();

  Future<void> _ensureLocationPermission() async {
    bool serviceEnabled;
    try {
      serviceEnabled = await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      throw const LocationException(
        'Location services are unavailable on this device.',
        type: LocationErrorType.unavailable,
      );
    }

    if (!serviceEnabled) {
      throw const LocationException(
        'Location services are turned off. Enable GPS in your device settings to track shots.',
        type: LocationErrorType.serviceDisabled,
      );
    }

    LocationPermission permission;
    try {
      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
    } catch (_) {
      throw const LocationException(
        'Location permission could not be requested on this browser or device.',
        type: LocationErrorType.unavailable,
      );
    }

    if (permission == LocationPermission.denied) {
      throw const LocationException(
        'Location permission denied. Allow location access to measure GPS distances.',
        type: LocationErrorType.permissionDenied,
      );
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        'Location permission is permanently denied. Enable it in app settings to use GPS.',
        type: LocationErrorType.permissionDeniedForever,
      );
    }
  }

  /// Checks location services and requests permission if needed, then returns
  /// the device's current high-accuracy GPS coordinates.
  Future<GpsCoordinate> getCurrentPosition() async {
    await _ensureLocationPermission();

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      return GpsCoordinate(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      throw const LocationException(
        'Could not read your GPS location. Please try again.',
        type: LocationErrorType.unavailable,
      );
    }
  }

  /// Streams live high-accuracy GPS coordinates via [Geolocator.getPositionStream].
  ///
  /// Throws a [LocationException] on the stream if location services are
  /// disabled, permissions are denied, or web/platform geolocation fails.
  Stream<GpsCoordinate> watchPosition() async* {
    await _ensureLocationPermission();

    try {
      final stream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 2,
        ),
      );
      await for (final position in stream) {
        yield GpsCoordinate(
          latitude: position.latitude,
          longitude: position.longitude,
        );
      }
    } on LocationException {
      rethrow;
    } catch (_) {
      throw const LocationException(
        'Live GPS updates are unavailable right now.',
        type: LocationErrorType.unavailable,
      );
    }
  }

  /// Calculates the distance in yards between two GPS coordinates.
  int distanceInYards({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) {
    final meters = Geolocator.distanceBetween(
      startLat,
      startLng,
      endLat,
      endLng,
    );
    return (meters * metersToYardsFactor).round();
  }

  /// Opens the platform app settings screen so the user can grant location
  /// permissions on mobile devices. Returns `false` if unavailable.
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }
}

final locationServiceProvider = Provider<LocationService>((ref) {
  return const LocationService();
});
