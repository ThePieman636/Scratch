import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scratch/services/weather_service.dart';

void main() {
  group('WeatherService (Open-Meteo)', () {
    test(
      'queries Open-Meteo with mph & fahrenheit params, parses response, and caches per ~0.01 deg for 15 minutes',
      () async {
        var calls = 0;
        Uri? lastUri;
        var currentTime = DateTime.utc(2026, 6, 15, 14, 0, 0);

        final service = WeatherService(
          nowProvider: () => currentTime,
          client: MockClient((request) async {
            calls++;
            lastUri = request.url;
            return http.Response(
              jsonEncode({
                'current': {
                  'temperature_2m': 68.4,
                  'wind_speed_10m': 11.2,
                  'wind_direction_10m': 225,
                },
              }),
              200,
            );
          }),
        );

        final first = await service.fetchWeather(
          latitude: 36.5681,
          longitude: -121.9491,
        );
        expect(first, isNotNull);
        expect(first!.temperatureF, closeTo(68.4, 0.01));
        expect(first.windSpeedMph, closeTo(11.2, 0.01));
        expect(first.windDirectionDeg, closeTo(225.0, 0.01));
        expect(calls, 1);
        expect(lastUri!.host, 'api.open-meteo.com');
        expect(lastUri!.path, '/v1/forecast');
        expect(
          lastUri!.queryParameters['current'],
          'temperature_2m,wind_speed_10m,wind_direction_10m',
        );
        expect(lastUri!.queryParameters['wind_speed_unit'], 'mph');
        expect(lastUri!.queryParameters['temperature_unit'], 'fahrenheit');

        // Nearby coordinate rounding to the same 0.01° hits cache within 15 minutes.
        currentTime = currentTime.add(const Duration(minutes: 10));
        final cached = await service.fetchWeather(
          latitude: 36.5699,
          longitude: -121.9510,
        );
        expect(cached, equals(first));
        expect(calls, 1);

        // After 15 minutes, cache entry expires and service refetches.
        currentTime = currentTime.add(const Duration(minutes: 6));
        final refreshed = await service.fetchWeather(
          latitude: 36.5681,
          longitude: -121.9491,
        );
        expect(refreshed, isNotNull);
        expect(calls, 2);
      },
    );

    test(
      'fails silently to null on timeout, HTTP error, or malformed JSON without caching failures',
      () async {
        var mode = 0;
        var calls = 0;
        final service = WeatherService(
          client: MockClient((_) async {
            calls++;
            if (mode == 0) throw TimeoutException('Open-Meteo timed out');
            if (mode == 1) return http.Response('Service Unavailable', 503);
            if (mode == 2) return http.Response('{not json', 200);
            return http.Response(
              jsonEncode({
                'current': {
                  'temperature_2m': 72.0,
                  'wind_speed_10m': 5.0,
                  'wind_direction_10m': 90.0,
                },
              }),
              200,
            );
          }),
        );

        expect(
          await service.fetchWeather(latitude: 37.2, longitude: -93.3),
          isNull,
        );
        mode = 1;
        expect(
          await service.fetchWeather(latitude: 37.2, longitude: -93.3),
          isNull,
        );
        mode = 2;
        expect(
          await service.fetchWeather(latitude: 37.2, longitude: -93.3),
          isNull,
        );
        mode = 3;
        final recovered = await service.fetchWeather(
          latitude: 37.2,
          longitude: -93.3,
        );
        expect(recovered, isNotNull);
        expect(recovered!.temperatureF, 72.0);
        expect(calls, 4);
      },
    );
  });
}
