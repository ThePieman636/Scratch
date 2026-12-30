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

        final service = OsmHoleImportService(
          client: client,
          fallbackOverpassUrls: const <String>[],
        );

        // Call 1: timeout -> networkFailure, empty map, not cached
        final first = await service.fetchHolesNearCourseWithStatus(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(first.holes, isEmpty);
        expect(first.status, OsmHoleImportStatus.networkFailure);

        // Call 2: HTTP 429 -> networkFailure, empty map, not cached
        final second = await service.fetchHolesNearCourseWithStatus(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(second.holes, isEmpty);
        expect(second.status, OsmHoleImportStatus.networkFailure);

        // Call 3: valid empty response -> unmapped, cached
        final third = await service.fetchHolesNearCourseWithStatus(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(third.holes, isEmpty);
        expect(third.status, OsmHoleImportStatus.unmapped);

        // Call 4: hits cache for valid unmapped course
        final fourth = await service.fetchHolesNearCourseWithStatus(
          latitude: 37.2000,
          longitude: -93.3000,
        );
        expect(fourth.holes, isEmpty);
        expect(fourth.status, OsmHoleImportStatus.unmapped);
        expect(callNumber, 3);
      },
    );

    test(
      'fuzzy course name normalization strips punctuation, apostrophes, and generic filler words',
      () {
        expect(
          normalizeCourseNameTokens("TPC Sawgrass - Dye's Valley Golf Course"),
          ['tpc', 'sawgrass', 'dyes', 'valley'],
        );
        expect(normalizeCourseNameTokens('Oak Hill Country Club'), [
          'oak',
          'hill',
        ]);
        expect(
          scoreCourseNameMatch(
            "Dye's Valley",
            "TPC Sawgrass - Dye's Valley Course",
          ),
          greaterThanOrEqualTo(0.85),
        );
        expect(
          scoreCourseNameMatch("Dye's Valley", 'TPC Sawgrass - Stadium Course'),
          lessThan(0.0),
        );
      },
    );

    test(
      'disambiguates 36-hole complex via type=sport, type=golf, and route=golf relations plus scorecard par/yardage matching (Dye\'s Valley 171y Par 3 vs Stadium 532y Par 5)',
      () async {
        // TPC Sawgrass complex center (~30.1975, -81.3945)
        // Hole 2 Stadium: ~532y Par 5 (closer to center!)
        // Hole 2 Dye's Valley: ~171y Par 3 (slightly further from center)
        final payload = {
          'elements': [
            // Relation type=sport for Stadium Course
            {
              'type': 'relation',
              'id': 9001,
              'tags': {
                'type': 'sport',
                'sport': 'golf',
                'name': 'TPC Sawgrass - Stadium Course',
              },
              'members': [
                {'type': 'way', 'ref': 1001, 'role': ''},
                {'type': 'way', 'ref': 1002, 'role': ''},
              ],
            },
            // Relation route=golf for Dye's Valley Course
            {
              'type': 'relation',
              'id': 9002,
              'tags': {
                'type': 'route',
                'route': 'golf',
                'name': "TPC Sawgrass - Dye's Valley Course",
              },
              'members': [
                {'type': 'way', 'ref': 2001, 'role': ''},
                {'type': 'way', 'ref': 2002, 'role': ''},
              ],
            },
            // Relation type=golf for a 3rd hole on Dye's Valley
            {
              'type': 'relation',
              'id': 9003,
              'tags': {'type': 'golf', 'name': "Dye's Valley Golf Club"},
              'members': [
                {'type': 'way', 'ref': 2003, 'role': ''},
              ],
            },
            // Stadium Hole 1 (~420y Par 4)
            {
              'type': 'way',
              'id': 1001,
              'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
              'geometry': [
                {'lat': 30.1970, 'lon': -81.3945},
                {'lat': 30.2005, 'lon': -81.3945},
              ],
            },
            // Stadium Hole 2 (~532y Par 5 — closer to complex center!)
            {
              'type': 'way',
              'id': 1002,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '5'},
              'geometry': [
                {'lat': 30.1975, 'lon': -81.3945},
                {'lat': 30.2019, 'lon': -81.3945},
              ],
            },
            // Dye's Valley Hole 1 (~410y Par 4)
            {
              'type': 'way',
              'id': 2001,
              'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
              'geometry': [
                {'lat': 30.1920, 'lon': -81.4020},
                {'lat': 30.1954, 'lon': -81.4020},
              ],
            },
            // Dye's Valley Hole 2 (~171y Par 3 — tee right next to Valley Hole 1 green)
            {
              'type': 'way',
              'id': 2002,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '3'},
              'geometry': [
                {'lat': 30.1956, 'lon': -81.4020},
                {'lat': 30.1970, 'lon': -81.4020},
              ],
            },
            // Dye's Valley Hole 3 (~390y Par 4)
            {
              'type': 'way',
              'id': 2003,
              'tags': {'golf': 'hole', 'ref': '3', 'par': '4'},
              'geometry': [
                {'lat': 30.1972, 'lon': -81.4020},
                {'lat': 30.2004, 'lon': -81.4020},
              ],
            },
          ],
        };

        final client = MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        );
        final service = OsmHoleImportService(client: client);

        // Selecting Dye's Valley picks the 171y Par 3 for Hole 2 and all Valley holes
        final valleyHoles = await service.fetchHolesNearCourse(
          latitude: 30.1975,
          longitude: -81.3945,
          courseName: "Dye's Valley",
          holeExpectations: const {
            1: (par: 4, yards: 410),
            2: (par: 3, yards: 171),
            3: (par: 4, yards: 390),
          },
        );

        expect(valleyHoles.keys, unorderedEquals([1, 2, 3]));
        expect(valleyHoles[2]!.par, 3);
        expect(valleyHoles[2]!.teePosition.latitude, closeTo(30.1956, 1e-5));
        expect(valleyHoles[2]!.greenPosition.latitude, closeTo(30.1970, 1e-5));
        expect(valleyHoles[3]!.teePosition.latitude, closeTo(30.1972, 1e-5));

        // Selecting Stadium Course (different cache key) picks the 532y Par 5 for Hole 2
        final stadiumHoles = await service.fetchHolesNearCourse(
          latitude: 30.1975,
          longitude: -81.3945,
          courseName: 'Stadium Course',
          holeExpectations: const {
            1: (par: 4, yards: 420),
            2: (par: 5, yards: 532),
          },
        );
        expect(stadiumHoles[2]!.par, 5);
        expect(stadiumHoles[2]!.teePosition.latitude, closeTo(30.1975, 1e-5));
        expect(stadiumHoles[2]!.greenPosition.latitude, closeTo(30.2019, 1e-5));
      },
    );

    test(
      'mismatch guard skips wildly incompatible holes instead of importing wrong-course pins',
      () {
        final payload = {
          'elements': [
            // Only Hole 2 available in OSM is a 530y Par 5 (wrong course)
            {
              'type': 'way',
              'id': 5002,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '5'},
              'geometry': [
                {'lat': 30.1975, 'lon': -81.3945},
                {'lat': 30.2019, 'lon': -81.3945},
              ],
            },
            // Only Hole 4 available in OSM is a 610y way (no par tag) vs 360y expected (>45% & >100y off)
            {
              'type': 'way',
              'id': 5004,
              'tags': {'golf': 'hole', 'ref': '4'},
              'geometry': [
                {'lat': 30.1975, 'lon': -81.3960},
                {'lat': 30.2025, 'lon': -81.3960},
              ],
            },
            // Hole 5 is compatible (~385y Par 4 vs expected 395y Par 4)
            {
              'type': 'way',
              'id': 5005,
              'tags': {'golf': 'hole', 'ref': '5', 'par': '4'},
              'geometry': [
                {'lat': 30.1975, 'lon': -81.3970},
                {'lat': 30.2007, 'lon': -81.3970},
              ],
            },
          ],
        };

        final service = OsmHoleImportService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );
        final parsed = service.parseOverpassHoles(
          payload,
          courseCenterLat: 30.1975,
          courseCenterLng: -81.3955,
          holeExpectations: const {
            2: (par: 3, yards: 171),
            4: (par: 4, yards: 360),
            5: (par: 4, yards: 395),
          },
        );

        expect(parsed.containsKey(2), isFalse);
        expect(parsed.containsKey(4), isFalse);
        expect(parsed.containsKey(5), isTrue);
      },
    );

    test(
      'falls back to backup Overpass mirror on primary timeout/429/5xx and geocodes missing course coordinates via Nominatim',
      () async {
        final requestedUrls = <String>[];
        final holePayload = {
          'elements': [
            {
              'type': 'way',
              'id': 801,
              'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
              'geometry': [
                {'lat': 30.1920, 'lon': -81.4020},
                {'lat': 30.1952, 'lon': -81.4020},
              ],
            },
          ],
        };

        final client = MockClient((request) async {
          requestedUrls.add(request.url.toString());
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode([
                {
                  'lat': '30.1940',
                  'lon': '-81.4020',
                  'class': 'leisure',
                  'type': 'golf_course',
                  'display_name': "Dye's Valley Course, Ponte Vedra Beach, FL",
                },
              ]),
              200,
            );
          }
          if (request.url.host == 'overpass-api.de') {
            expect(request.bodyFields['data'], contains('around:2000,'));
            return http.Response('Gateway Timeout', 504);
          }
          if (request.url.host == 'overpass.kumi.systems') {
            return http.Response(jsonEncode(holePayload), 200);
          }
          return http.Response('Not found', 404);
        });

        final service = OsmHoleImportService(client: client);
        final result = await service.fetchHolesNearCourseWithStatus(
          courseName: "Dye's Valley",
        );

        expect(result.status, OsmHoleImportStatus.success);
        expect(result.holes.containsKey(1), isTrue);
        expect(result.resolvedCourseCenter?.latitude, closeTo(30.1940, 1e-4));
        expect(
          requestedUrls.any((u) => u.contains('nominatim.openstreetmap.org')),
          isTrue,
        );
        expect(requestedUrls.any((u) => u.contains('overpass-api.de')), isTrue);
        expect(
          requestedUrls.any((u) => u.contains('overpass.kumi.systems')),
          isTrue,
        );
      },
    );

    test(
      'uses spatial continuity from adjacent matched holes when duplicate hole refs lack course tags',
      () {
        final payload = {
          'elements': [
            // Anchor Hole 1 uniquely matched via course relation at south cluster (~30.1900)
            {
              'type': 'relation',
              'id': 7001,
              'tags': {'type': 'golf', 'name': 'South Pines Course'},
              'members': [
                {'type': 'way', 'ref': 7101, 'role': ''},
              ],
            },
            {
              'type': 'way',
              'id': 7101,
              'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
              'geometry': [
                {'lat': 30.1890, 'lon': -81.4000},
                {'lat': 30.1920, 'lon': -81.4000},
              ],
            },
            // Untagged Hole 2 (North course, closer to complex center 30.1980, far from Hole 1 green)
            {
              'type': 'way',
              'id': 7201,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '4'},
              'geometry': [
                {'lat': 30.1980, 'lon': -81.4000},
                {'lat': 30.2010, 'lon': -81.4000},
              ],
            },
            // Untagged Hole 2 (South course, tee 30m from South Hole 1 green -> spatial continuity wins!)
            {
              'type': 'way',
              'id': 7202,
              'tags': {'golf': 'hole', 'ref': '2', 'par': '4'},
              'geometry': [
                {'lat': 30.1923, 'lon': -81.4000},
                {'lat': 30.1953, 'lon': -81.4000},
              ],
            },
          ],
        };

        final service = OsmHoleImportService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );
        final parsed = service.parseOverpassHoles(
          payload,
          courseCenterLat: 30.1980,
          courseCenterLng: -81.4000,
          courseName: 'South Pines',
        );

        expect(parsed[2]!.teePosition.latitude, closeTo(30.1923, 1e-5));
      },
    );
  });
}
