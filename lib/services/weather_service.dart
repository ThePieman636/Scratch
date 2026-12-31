import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Current course weather snapshot returned by Open-Meteo.
class CourseWeather {
  /// Air temperature in degrees Fahrenheit.
  final double temperatureF;

  /// Sustained wind speed at 10 m above ground in miles per hour.
  final double windSpeedMph;

  /// Meteorological wind direction in degrees (0° = blowing FROM North,
  /// 90° = FROM East, 180° = FROM South, 270° = FROM West).
  final double windDirectionDeg;

  /// Timestamp when this weather snapshot was fetched.
  final DateTime fetchedAt;

  const CourseWeather({
    required this.temperatureF,
    required this.windSpeedMph,
    required this.windDirectionDeg,
    required this.fetchedAt,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CourseWeather &&
        other.temperatureF == temperatureF &&
        other.windSpeedMph == windSpeedMph &&
        other.windDirectionDeg == windDirectionDeg &&
        other.fetchedAt == fetchedAt;
  }

  @override
  int get hashCode =>
      Object.hash(temperatureF, windSpeedMph, windDirectionDeg, fetchedAt);
}

/// Fetches live wind & temperature from Open-Meteo with a 15-minute in-memory
/// cache keyed by coordinates rounded to ~0.01° (~1.1 km).
///
/// Failures (timeout, offline, HTTP errors, malformed JSON) fail silently to
/// `null` so the active round map is never blocked.
class WeatherService {
  static const String defaultBaseUrl = 'https://api.open-meteo.com/v1/forecast';
  static const Duration defaultTimeout = Duration(seconds: 8);
  static const Duration defaultCacheTtl = Duration(minutes: 15);

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;
  final Duration cacheTtl;
  final DateTime Function() _now;

  final Map<String, CourseWeather> _cache = <String, CourseWeather>{};

  WeatherService({
    http.Client? client,
    this.baseUrl = defaultBaseUrl,
    this.timeout = defaultTimeout,
    this.cacheTtl = defaultCacheTtl,
    DateTime Function()? nowProvider,
  }) : _client = client ?? http.Client(),
       _now = nowProvider ?? DateTime.now;

  /// Rounds coordinates to 2 decimal places (~0.01°) for cache deduplication.
  static String cacheKeyFor(double latitude, double longitude) {
    return '${latitude.toStringAsFixed(2)},${longitude.toStringAsFixed(2)}';
  }

  /// Synchronously returns a non-expired cached weather entry if present.
  CourseWeather? getCachedWeather({
    required double latitude,
    required double longitude,
  }) {
    final key = cacheKeyFor(latitude, longitude);
    final cached = _cache[key];
    if (cached == null) return null;
    if (_now().difference(cached.fetchedAt) >= cacheTtl) {
      _cache.remove(key);
      return null;
    }
    return cached;
  }

  /// Fetches live weather for ([latitude], [longitude]), returning a cached
  /// snapshot when available and within [cacheTtl]. Returns `null` on any
  /// network, timeout, or parsing error.
  Future<CourseWeather?> fetchWeather({
    required double latitude,
    required double longitude,
  }) async {
    final cached = getCachedWeather(latitude: latitude, longitude: longitude);
    if (cached != null) return cached;

    final uri = Uri.parse(baseUrl).replace(
      queryParameters: <String, String>{
        'latitude': latitude.toStringAsFixed(4),
        'longitude': longitude.toStringAsFixed(4),
        'current': 'temperature_2m,wind_speed_10m,wind_direction_10m',
        'wind_speed_unit': 'mph',
        'temperature_unit': 'fahrenheit',
      },
    );

    try {
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final current = decoded['current'];
      if (current is! Map<String, dynamic>) return null;

      final temp = _parseDouble(current['temperature_2m']);
      final windSpeed = _parseDouble(current['wind_speed_10m']);
      final windDir = _parseDouble(current['wind_direction_10m']);
      if (temp == null || windSpeed == null || windDir == null) return null;

      final normalizedWindDir = ((windDir % 360.0) + 360.0) % 360.0;
      final weather = CourseWeather(
        temperatureF: temp,
        windSpeedMph: windSpeed < 0 ? 0.0 : windSpeed,
        windDirectionDeg: normalizedWindDir,
        fetchedAt: _now(),
      );
      _cache[cacheKeyFor(latitude, longitude)] = weather;
      return weather;
    } catch (_) {
      return null;
    }
  }

  /// Clears the in-memory weather cache.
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

/// Rounded coordinate key (~0.01°) so Riverpod does not refetch on tiny GPS jitter.
typedef WeatherCoordinateKey = ({int latE2, int lngE2});

WeatherCoordinateKey weatherKeyFromLatLng(LatLng point) => (
  latE2: (point.latitude * 100).round(),
  lngE2: (point.longitude * 100).round(),
);

final weatherServiceProvider = Provider<WeatherService>((ref) {
  return WeatherService();
});

final courseWeatherProvider = FutureProvider.autoDispose
    .family<CourseWeather?, WeatherCoordinateKey>((ref, key) {
      final service = ref.watch(weatherServiceProvider);
      return service.fetchWeather(
        latitude: key.latE2 / 100.0,
        longitude: key.lngE2 / 100.0,
      );
    });
