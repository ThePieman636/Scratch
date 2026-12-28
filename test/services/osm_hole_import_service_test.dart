import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/services/osm_hole_import_service.dart';

void main() {
  group('OSM hole geometry helpers', () {
    test(
      'computePolygonCentroid returns exact center for closed rectangle',
      () {
        final square = <LatLng>[
          const LatLng(37.2000, -93.3000),
          const LatLng(37.2000, -93.2996),
          const LatLng(37.2004, -93.2996),
          const LatLng(37.2004, -93.3000),
          const LatLng(37.2000, -93.3000),
        ];

        final centroid = computePolygonCentroid(square);
        expect(centroid.latitude, closeTo(37.2002, 1e-6));
        expect(centroid.longitude, closeTo(-93.2998, 1e-6));
      },
    );

    test(
      'computePolygonCentroid falls back to arithmetic mean on colinear ring',
      () {
        final colinear = <LatLng>[
          const LatLng(37.2000, -93.3000),
          const LatLng(37.2002, -93.3000),
          const LatLng(37.2004, -93.3000),
        ];

        final centroid = computePolygonCentroid(colinear);
        expect(centroid.latitude, closeTo(37.2002, 1e-6));
        expect(centroid.longitude, closeTo(-93.3000, 1e-6));
      },
    );

    test(
      'isPointInPolygon detects interior and exterior points accurately',
      () {
        final greenPoly = <LatLng>[
          const LatLng(37.2000, -93.3000),
          const LatLng(37.2000, -93.2996),
          const LatLng(37.2004, -93.2996),
          const LatLng(37.2004, -93.3000),
        ];

        expect(
          isPointInPolygon(const LatLng(37.2002, -93.2998), greenPoly),
          isTrue,
        );
        expect(
          isPointInPolygon(const LatLng(37.2010, -93.2998), greenPoly),
          isFalse,
        );
      },
    );

    test(
      'computeGreenFrontAndBack projects front and back along approach axis',
      () {
        // Tee due south of a rectangular green running north-south
        const tee = LatLng(37.1980, -93.2998);
        final greenPoly = <LatLng>[
          const LatLng(37.2000, -93.3000),
          const LatLng(37.2000, -93.2996),
          const LatLng(37.2004, -93.2996),
          const LatLng(37.2004, -93.3000),
        ];
        final center = computePolygonCentroid(greenPoly);

        final bounds = computeGreenFrontAndBack(
          tee: tee,
          greenCenter: center,
          greenPolygon: greenPoly,
        );

        expect(bounds, isNotNull);
        expect(bounds!.front.latitude, closeTo(37.2000, 1e-5));
        expect(bounds.back.latitude, closeTo(37.2004, 1e-5));

        final frontYards = calculateYardageBetween(
          startLat: tee.latitude,
          startLng: tee.longitude,
          endLat: bounds.front.latitude,
          endLng: bounds.front.longitude,
        );
        final centerYards = calculateYardageBetween(
          startLat: tee.latitude,
          startLng: tee.longitude,
          endLat: center.latitude,
          endLng: center.longitude,
        );
        final backYards = calculateYardageBetween(
          startLat: tee.latitude,
          startLng: tee.longitude,
          endLat: bounds.back.latitude,
          endLng: bounds.back.longitude,
        );
        expect(frontYards, lessThan(centerYards));
        expect(centerYards, lessThan(backYards));
      },
    );
  });

  group('OsmHoleImportService', () {
    test(
      'parses golf=hole ways, snaps surrounding & nearby golf=green polygons, and ignores invalid refs',
      () async {
        final overpassPayload = {
          'elements': [
            // Hole 1: final point lands inside a golf=green polygon (slightly off-center)
            {
              'type': 'way',
              'id': 101,
              'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
              'geometry': [
                {'lat': 37.1970, 'lon': -93.3000},
                {'lat': 37.1985, 'lon': -93.3000},
                {'lat': 37.2001, 'lon': -93.2999},
              ],
            },
            // Surrounding green polygon for Hole 1 (centroid at 37.2002, -93.2998)
            {
              'type': 'way',
              'id': 201,
              'tags': {'golf': 'green'},
              'geometry': [
                {'lat': 37.2000, 'lon': -93.3000},
                {'lat': 37.2000, 'lon': -93.2996},
                {'lat': 37.2004, 'lon': -93.2996},
                {'lat': 37.2004, 'lon': -93.3000},
                {'lat': 37.2000, 'lon': -93.3000},
              ],
            },
            // Hole 2: final point is ~20m short of its golf=green polygon -> should snap
            {
              'type': 'way',
              'id': 102,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '3'},
              'geometry': [
                {'lat': 37.2005, 'lon': -93.2980},
                {'lat': 37.2018, 'lon': -93.2980},
              ],
            },
            {
              'type': 'way',
              'id': 202,
              'tags': {'golf': 'green'},
              'geometry': [
                {'lat': 37.2019, 'lon': -93.2982},
                {'lat': 37.2019, 'lon': -93.2978},
                {'lat': 37.2021, 'lon': -93.2978},
                {'lat': 37.2021, 'lon': -93.2982},
                {'lat': 37.2019, 'lon': -93.2982},
              ],
            },
            // Hole 3: no nearby green polygon -> keeps raw final coordinate
            {
              'type': 'way',
              'id': 103,
              'tags': {'golf': 'hole', 'ref': '3'},
              'geometry': [
                {'lat': 37.2050, 'lon': -93.2900},
                {'lat': 37.2080, 'lon': -93.2900},
              ],
            },
            // Invalid refs that must be ignored
            {
              'type': 'way',
              'id': 104,
              'tags': {'golf': 'hole', 'ref': '19'},
              'geometry': [
                {'lat': 37.2000, 'lon': -93.3000},
                {'lat': 37.2010, 'lon': -93.3000},
              ],
            },
            {
              'type': 'way',
              'id': 105,
              'tags': {'golf': 'hole', 'ref': 'practice'},
              'geometry': [
                {'lat': 37.2000, 'lon': -93.3000},
                {'lat': 37.2010, 'lon': -93.3000},
              ],
            },
            // Single-point way must be ignored
            {
              'type': 'way',
              'id': 106,
              'tags': {'golf': 'hole', 'ref': '4'},
              'geometry': [
                {'lat': 37.2000, 'lon': -93.3000},
              ],
            },
          ],
        };

        var requestCount = 0;
        final client = MockClient((request) async {
          requestCount++;
          expect(request.method, 'POST');
          expect(request.bodyFields['data'], contains('way["golf"="hole"]'));
          expect(request.bodyFields['data'], contains('way["golf"="green"]'));
          return http.Response(jsonEncode(overpassPayload), 200);
        });

        final service = OsmHoleImportService(client: client);
        final holes = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.2990,
        );

        expect(requestCount, 1);
        expect(holes.keys, unorderedEquals([1, 2, 3]));

        // Hole 1: snapped to surrounding green polygon centroid + front/back computed
        final hole1 = holes[1]!;
        expect(hole1.teePosition.latitude, closeTo(37.1970, 1e-6));
        expect(hole1.teePosition.longitude, closeTo(-93.3000, 1e-6));
        expect(hole1.greenPosition.latitude, closeTo(37.2002, 1e-6));
        expect(hole1.greenPosition.longitude, closeTo(-93.2998, 1e-6));
        expect(hole1.snappedToGreenPolygon, isTrue);
        expect(hole1.greenFrontPosition, isNotNull);
        expect(hole1.greenBackPosition, isNotNull);
        expect(hole1.par, 4);

        // Hole 2: snapped to nearest green polygon centroid within 60m
        final hole2 = holes[2]!;
        expect(hole2.greenPosition.latitude, closeTo(37.2020, 1e-6));
        expect(hole2.greenPosition.longitude, closeTo(-93.2980, 1e-6));
        expect(hole2.snappedToGreenPolygon, isTrue);
        expect(hole2.par, 3);

        // Hole 3: raw final node kept because no green polygon is within 60m
        final hole3 = holes[3]!;
        expect(hole3.greenPosition.latitude, closeTo(37.2080, 1e-6));
        expect(hole3.greenPosition.longitude, closeTo(-93.2900, 1e-6));
        expect(hole3.snappedToGreenPolygon, isFalse);
        expect(hole3.greenFrontPosition, isNull);

        // Second call uses in-memory cache (no additional HTTP call)
        final cachedHoles = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.2990,
        );
        expect(requestCount, 1);
        expect(cachedHoles.length, 3);
      },
    );

    test(
      'prefers hole way closest to course center on duplicate ref',
      () async {
        final payload = {
          'elements': [
            // Distant neighboring course's Hole 1
            {
              'type': 'way',
              'id': 301,
              'tags': {'golf': 'hole', 'ref': '1'},
              'geometry': [
                {'lat': 37.2120, 'lon': -93.3000},
                {'lat': 37.2140, 'lon': -93.3000},
              ],
            },
            // Target course's Hole 1 (close to center 37.2000, -93.3000)
            {
              'type': 'way',
              'id': 302,
              'tags': {'golf': 'hole', 'ref': '1'},
              'geometry': [
                {'lat': 37.1995, 'lon': -93.3000},
                {'lat': 37.2015, 'lon': -93.3000},
              ],
            },
          ],
        };

        final client = MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        );
        final service = OsmHoleImportService(client: client);
        final holes = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );

        expect(holes.length, 1);
        expect(holes[1]!.teePosition.latitude, closeTo(37.1995, 1e-6));
        expect(holes[1]!.greenPosition.latitude, closeTo(37.2015, 1e-6));
      },
    );

    test(
      'pairs ref-tagged golf=tee and golf=green when no golf=hole way exists',
      () async {
        final payload = {
          'elements': [
            {
              'type': 'node',
              'id': 401,
              'lat': 37.1980,
              'lon': -93.3000,
              'tags': {'golf': 'tee', 'ref': '5'},
            },
            {
              'type': 'way',
              'id': 402,
              'tags': {'golf': 'green', 'ref': '5'},
              'geometry': [
                {'lat': 37.2000, 'lon': -93.3002},
                {'lat': 37.2000, 'lon': -93.2998},
                {'lat': 37.2004, 'lon': -93.2998},
                {'lat': 37.2004, 'lon': -93.3002},
              ],
            },
          ],
        };

        final client = MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        );
        final service = OsmHoleImportService(client: client);
        final holes = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );

        expect(holes.containsKey(5), isTrue);
        expect(holes[5]!.teePosition.latitude, closeTo(37.1980, 1e-6));
        expect(holes[5]!.greenPosition.latitude, closeTo(37.2002, 1e-6));
        expect(holes[5]!.snappedToGreenPolygon, isTrue);
      },
    );

    test(
      'fails silently on timeout, HTTP error, and empty course without caching failures',
      () async {
        var callNumber = 0;
        final client = MockClient((_) async {
          callNumber++;
          if (callNumber == 1) {
            throw TimeoutException('Overpass timed out');
          }
          if (callNumber == 2) {
            return http.Response('Too Many Requests', 429);
          }
          return http.Response(jsonEncode({'elements': []}), 200);
        });

        final service = OsmHoleImportService(client: client);

        // Call 1: timeout -> empty map, not cached
        final first = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(first, isEmpty);

        // Call 2: HTTP 429 -> empty map, not cached
        final second = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(second, isEmpty);

        // Call 3: valid empty response -> empty map, cached
        final third = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(third, isEmpty);

        // Call 4: hits cache for valid empty course
        final fourth = await service.fetchHolesNearCourse(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(fourth, isEmpty);
        expect(callNumber, 3);
      },
    );
  });
}
