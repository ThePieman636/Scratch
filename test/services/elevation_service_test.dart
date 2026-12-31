import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/services/elevation_service.dart';

void main() {
  group('ElevationService (USGS EPQS primary + Open-Meteo fallback)', () {
    test(
      'queries USGS EPQS in feet and caches coordinates rounded to 5 decimal places',
      () async {
        var usgsCalls = 0;
        var openMeteoCalls = 0;
        Uri? capturedUsgsUri;

        final service = ElevationService(
          client: MockClient((request) async {
            if (request.url.host == 'epqs.nationalmap.gov') {
              usgsCalls++;
              capturedUsgsUri = request.url;
              return http.Response(jsonEncode({'value': '1285.42'}), 200);
            }
            openMeteoCalls++;
            return http.Response(
              jsonEncode({
                'elevation': [391.8],
              }),
              200,
            );
          }),
        );

        const pointA = LatLng(37.197512, -93.300014);
        final elev1 = await service.getElevationFeet(pointA);
        expect(elev1, closeTo(1285.42, 0.01));
        expect(usgsCalls, 1);
        expect(openMeteoCalls, 0);
        expect(capturedUsgsUri!.queryParameters['wkid'], '4326');
        expect(capturedUsgsUri!.queryParameters['units'], 'Feet');
        expect(capturedUsgsUri!.queryParameters['includeDate'], 'false');

        // Coordinate rounding to identical 5-decimal key hits memory cache (0 new calls).
        const nearPointA = LatLng(37.197514, -93.300011);
        final elev2 = await service.getElevationFeet(nearPointA);
        expect(elev2, closeTo(1285.42, 0.01));
        expect(
          service.getCachedElevationFeet(nearPointA),
          closeTo(1285.42, 0.01),
        );
        expect(usgsCalls, 1);
        expect(openMeteoCalls, 0);
      },
    );

    test(
      'falls back to batched Open-Meteo Elevation (meters -> feet) on USGS sentinel <= -10000, timeout, or CORS/network error',
      () async {
        var usgsCalls = 0;
        var openMeteoCalls = 0;
        Uri? openMeteoUri;

        final service = ElevationService(
          client: MockClient((request) async {
            if (request.url.host == 'epqs.nationalmap.gov') {
              usgsCalls++;
              final y = double.parse(request.url.queryParameters['y']!);
              if (y > 50.0) {
                // Out of US coverage sentinel (-1000000).
                return http.Response(jsonEncode({'value': -1000000}), 200);
              }
              throw http.ClientException('Simulated CORS / network block');
            }
            if (request.url.host == 'api.open-meteo.com') {
              openMeteoCalls++;
              openMeteoUri = request.url;
              return http.Response(
                jsonEncode({
                  'elevation': [100.0, 115.0],
                }),
                200,
              );
            }
            return http.Response('Not Found', 404);
          }),
        );

        const p1 = LatLng(
          56.34300,
          -2.80200,
        ); // St Andrews (sentinel from USGS)
        const p2 = LatLng(
          36.56800,
          -121.95000,
        ); // Pebble Beach (CORS/network error)

        final elevations = await service.getElevationsFeet(<LatLng>[p1, p2]);
        expect(usgsCalls, 2);
        expect(openMeteoCalls, 1);
        expect(openMeteoUri!.path, '/v1/elevation');
        expect(elevations[0], closeTo(100.0 * 3.280839895, 0.05));
        expect(elevations[1], closeTo(115.0 * 3.280839895, 0.05));

        // Second lookup is served entirely from cache.
        final cached = await service.getElevationsFeet(<LatLng>[p1, p2]);
        expect(cached, equals(elevations));
        expect(usgsCalls, 2);
        expect(openMeteoCalls, 1);
      },
    );

    test(
      'returns nulls silently when both USGS and Open-Meteo fail or time out',
      () async {
        final service = ElevationService(
          client: MockClient((request) async {
            if (request.url.host == 'epqs.nationalmap.gov') {
              throw TimeoutException('USGS timeout');
            }
            return http.Response('Upstream error', 502);
          }),
        );

        final results = await service.getElevationsFeet(const <LatLng>[
          LatLng(36.56800, -121.95000),
          LatLng(36.57100, -121.95000),
        ]);
        expect(results, equals(<double?>[null, null]));
      },
    );
  });
}
