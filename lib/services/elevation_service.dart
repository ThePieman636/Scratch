import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Queries point elevations in feet using USGS EPQS as primary source with
/// automatic fallback to Open-Meteo Elevation (converting meters to feet) when
/// USGS fails, times out, hits CORS on web, or returns an out-of-coverage
/// sentinel value (`<= -10000`).
///
/// Elevations are cached in memory by coordinates rounded to 5 decimal places
/// (~1.1 m precision) so repeated hole views and drags make zero redundant calls.
class ElevationService {
  static const String defaultUsgsBaseUrl =
      'https://epqs.nationalmap.gov/v1/json';
  static const String defaultOpenMeteoBaseUrl =
      'https://api.open-meteo.com/v1/elevation';
  static const Duration defaultUsgsTimeout = Duration(seconds: 4);
  static const Duration defaultOpenMeteoTimeout = Duration(seconds: 6);
  static const double metersToFeetFactor = 3.280839895;
  static const double usgsInvalidSentinelThreshold = -10000.0;

  final http.Client _client;
  final String usgsBaseUrl;
  final String openMeteoBaseUrl;
  final Duration usgsTimeout;
  final Duration openMeteoTimeout;

  final Map<String, double> _cache = <String, double>{};

  ElevationService({
    http.Client? client,
    this.usgsBaseUrl = defaultUsgsBaseUrl,
    this.openMeteoBaseUrl = defaultOpenMeteoBaseUrl,
    this.usgsTimeout = defaultUsgsTimeout,
    this.openMeteoTimeout = defaultOpenMeteoTimeout,
  }) : _client = client ?? http.Client();

  /// Cache key rounded to 5 decimal places (~1.1 m precision).
  static String cacheKeyFor(LatLng point) {
    return '${point.latitude.toStringAsFixed(5)},${point.longitude.toStringAsFixed(5)}';
  }

  /// Synchronously returns cached elevation in feet if already fetched.
  double? getCachedElevationFeet(LatLng point) {
    return _cache[cacheKeyFor(point)];
  }

  /// Fetches elevation in feet for a single [point], returning `null` if all
  /// providers fail or are offline.
  Future<double?> getElevationFeet(LatLng point) async {
    final results = await getElevationsFeet(<LatLng>[point]);
    return results.isEmpty ? null : results.first;
  }

  /// Fetches elevations in feet for a list of [points] in matching order.
  ///
  /// Uses cached values first; for uncached coordinates, queries USGS EPQS in
  /// parallel (4s timeout) and falls back to a single batched Open-Meteo
  /// Elevation request for any coordinates that USGS could not resolve.
  Future<List<double?>> getElevationsFeet(List<LatLng> points) async {
    if (points.isEmpty) return const <double?>[];

    final results = List<double?>.filled(points.length, null);
    final uncachedIndicesByKey = <String, List<int>>{};
    final uniqueUncachedPoints = <String, LatLng>{};

    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final key = cacheKeyFor(point);
      final cached = _cache[key];
      if (cached != null) {
        results[i] = cached;
      } else {
        uncachedIndicesByKey.putIfAbsent(key, () => <int>[]).add(i);
        uniqueUncachedPoints[key] = point;
      }
    }

    if (uniqueUncachedPoints.isEmpty) return results;

    final pendingKeys = uniqueUncachedPoints.keys.toList(growable: false);
    final usgsValues = await Future.wait<double?>(
      pendingKeys.map(
        (key) => _fetchUsgsElevationFeet(uniqueUncachedPoints[key]!),
      ),
    );

    final fallbackKeys = <String>[];
    for (var i = 0; i < pendingKeys.length; i++) {
      final key = pendingKeys[i];
      final value = usgsValues[i];
      if (value != null) {
        _cache[key] = value;
        for (final idx in uncachedIndicesByKey[key]!) {
          results[idx] = value;
        }
      } else {
        fallbackKeys.add(key);
      }
    }

    if (fallbackKeys.isNotEmpty) {
      final fallbackPoints = fallbackKeys
          .map((key) => uniqueUncachedPoints[key]!)
          .toList(growable: false);
      final openMeteoValues = await _fetchOpenMeteoElevationsFeet(
        fallbackPoints,
      );
      for (
        var i = 0;
        i < fallbackKeys.length && i < openMeteoValues.length;
        i++
      ) {
        final value = openMeteoValues[i];
        if (value != null) {
          final key = fallbackKeys[i];
          _cache[key] = value;
          for (final idx in uncachedIndicesByKey[key]!) {
            results[idx] = value;
          }
        }
      }
    }

    return results;
  }

  Future<double?> _fetchUsgsElevationFeet(LatLng point) async {
    final uri = Uri.parse(usgsBaseUrl).replace(
      queryParameters: <String, String>{
        'x': point.longitude.toStringAsFixed(6),
        'y': point.latitude.toStringAsFixed(6),
        'wkid': '4326',
        'units': 'Feet',
        'includeDate': 'false',
      },
    );

    try {
      final response = await _client.get(uri).timeout(usgsTimeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final value = _parseDouble(decoded['value']);
      if (value == null || value <= usgsInvalidSentinelThreshold) {
        return null;
      }
      return value;
    } catch (_) {
      return null;
    }
  }

  Future<List<double?>> _fetchOpenMeteoElevationsFeet(
    List<LatLng> points,
  ) async {
    if (points.isEmpty) return const <double?>[];

    final latitudes = points
        .map((p) => p.latitude.toStringAsFixed(6))
        .join(',');
    final longitudes = points
        .map((p) => p.longitude.toStringAsFixed(6))
        .join(',');

    final uri = Uri.parse(openMeteoBaseUrl).replace(
      queryParameters: <String, String>{
        'latitude': latitudes,
        'longitude': longitudes,
      },
    );

    try {
      final response = await _client.get(uri).timeout(openMeteoTimeout);
      if (response.statusCode != 200) {
        return List<double?>.filled(points.length, null);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return List<double?>.filled(points.length, null);
      }

      final rawElevations = decoded['elevation'];
      if (rawElevations is! List) {
        return List<double?>.filled(points.length, null);
      }

      return List<double?>.generate(points.length, (index) {
        if (index >= rawElevations.length) return null;
        final meters = _parseDouble(rawElevations[index]);
        if (meters == null || meters <= usgsInvalidSentinelThreshold) {
          return null;
        }
        return meters * metersToFeetFactor;
      });
    } catch (_) {
      return List<double?>.filled(points.length, null);
    }
  }

  /// Clears the in-memory elevation cache.
  void clearCache() => _cache.clear();

  static double? _parseDouble(dynamic value) {
    if (value is num && value.isFinite) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return null;
  }
}

final elevationServiceProvider = Provider<ElevationService>((ref) {
  return ElevationService();
});
