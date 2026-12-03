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

  /// Checks location services and requests permission if needed, then returns
  /// the device's current high-accuracy GPS coordinates.
  Future<GpsCoordinate> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationException(
        'Location services are turned off. Enable GPS in your device settings to track shots.',
        type: LocationErrorType.serviceDisabled,
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationException(
          'Location permission denied. Allow location access to measure GPS shot distances.',
          type: LocationErrorType.permissionDenied,
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        'Location permission is permanently denied. Enable it in app settings to track shots.',
        type: LocationErrorType.permissionDeniedForever,
      );
    }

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
}

final locationServiceProvider = Provider<LocationService>((ref) {
  return const LocationService();
});
