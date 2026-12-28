import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/services/course_api_service.dart';
import 'package:scratch/services/location_course_search_service.dart';

void main() {
  group('matchUsStateQuery', () {
    test('matches full US state names and 2-letter abbreviations', () {
      final missouri = matchUsStateQuery('Missouri');
      expect(missouri?.code, 'MO');
      expect(missouri?.name, 'Missouri');

      final mo = matchUsStateQuery(' mo ');
      expect(mo?.code, 'MO');
      expect(mo?.name, 'Missouri');

      expect(matchUsStateQuery('Springfield, MO'), isNull);
      expect(matchUsStateQuery('65804'), isNull);
    });
  });

  group('LocationCourseSearchService - Nominatim geocoding', () {
    test(
      'sends countrycodes=us and User-Agent header, parses coordinates/bbox, and caches queries',
      () async {
        var calls = 0;
        final mockClient = MockClient((request) async {
          calls++;
          expect(request.url.host, 'nominatim.openstreetmap.org');
          expect(request.url.queryParameters['format'], 'json');
          expect(request.url.queryParameters['countrycodes'], 'us');
          expect(request.url.queryParameters['q'], 'Springfield, MO');
          expect(request.headers['User-Agent'], osmUserAgent);

          return http.Response(
            jsonEncode([
              {
                'display_name': 'Springfield, Greene County, Missouri, USA',
                'lat': '37.2089572',
                'lon': '-93.2922989',
                'boundingbox': ['37.11', '37.27', '-93.37', '-93.21'],
                'osm_type': 'relation',
                'osm_id': 123456,
                'addresstype': 'city',
                'address': {
                  'city': 'Springfield',
                  'state': 'Missouri',
                  'ISO3166-2-lvl4': 'US-MO',
                },
              },
            ]),
            200,
          );
        });

        final service = LocationCourseSearchService(client: mockClient);

        final first = await service.geocodeUsLocation('Springfield, MO');
        expect(first.latitude, closeTo(37.2089572, 1e-6));
        expect(first.longitude, closeTo(-93.2922989, 1e-6));
        expect(first.stateCode, 'MO');
        expect(first.stateName, 'Missouri');
        expect(first.hasBoundingBox, isTrue);
        expect(first.isState, isFalse);

        // Repeat lookup with different casing hits in-memory geocode cache.
        final second = await service.geocodeUsLocation('  springfield, mo ');
        expect(second.latitude, first.latitude);
        expect(calls, 1);
      },
    );

    test('throws locationNotFound on empty Nominatim result', () async {
      final mockClient = MockClient((_) async => http.Response('[]', 200));
      final service = LocationCourseSearchService(client: mockClient);

      expect(
        () => service.geocodeUsLocation('Nowhereville, ZZ'),
        throwsA(
          isA<LocationCourseSearchException>().having(
            (e) => e.type,
            'type',
            LocationCourseSearchErrorType.locationNotFound,
          ),
        ),
      );
    });

    test(
      'throws rateLimited on HTTP 429 and network on ClientException',
      () async {
        final rateLimitService = LocationCourseSearchService(
          client: MockClient((_) async => http.Response('Too many', 429)),
        );
        await expectLater(
          rateLimitService.geocodeUsLocation('Dallas, TX'),
          throwsA(
            isA<LocationCourseSearchException>().having(
              (e) => e.type,
              'type',
              LocationCourseSearchErrorType.rateLimited,
            ),
          ),
        );

        final networkService = LocationCourseSearchService(
          client: MockClient((_) => throw http.ClientException('offline')),
        );
        await expectLater(
          networkService.geocodeUsLocation('Dallas, TX'),
          throwsA(
            isA<LocationCourseSearchException>().having(
              (e) => e.type,
              'type',
              LocationCourseSearchErrorType.network,
            ),
          ),
        );
      },
    );
  });

  group('LocationCourseSearchService - Overpass parsing, sorting & caching', () {
    test(
      'parses node/way/relation elements, skips unnamed, deduplicates, sorts nearest-first, and caches results',
      () async {
        var overpassCalls = 0;
        final mockClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode([
                {
                  'display_name': 'Springfield, Missouri, USA',
                  'lat': '37.2090',
                  'lon': '-93.2923',
                  'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
                },
              ]),
              200,
            );
          }

          overpassCalls++;
          expect(request.url.host, 'overpass-api.de');
          expect(request.headers['User-Agent'], osmUserAgent);
          expect(request.bodyFields['data'], contains('around:24140'));

          return http.Response(
            jsonEncode({
              'elements': [
                // Farther way (~10 miles away)
                {
                  'type': 'way',
                  'id': 1001,
                  'center': {'lat': 37.3500, 'lon': -93.2923},
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Farther Links',
                    'addr:city': 'Strafford',
                    'addr:state': 'MO',
                  },
                },
                // Unnamed course -> must be ignored
                {
                  'type': 'way',
                  'id': 1002,
                  'center': {'lat': 37.2100, 'lon': -93.2923},
                  'tags': {'leisure': 'golf_course'},
                },
                // Closest node (~1 mile away)
                {
                  'type': 'node',
                  'id': 1003,
                  'lat': 37.2230,
                  'lon': -93.2923,
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Horton Smith Golf Course',
                    'addr:city': 'Springfield',
                  },
                },
                // Duplicate way of Horton Smith right next to the node -> deduplicated
                {
                  'type': 'way',
                  'id': 1004,
                  'center': {'lat': 37.2235, 'lon': -93.2925},
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Horton Smith Golf Course',
                  },
                },
                // Mid-distance relation (~4 miles away)
                {
                  'type': 'relation',
                  'id': 1005,
                  'center': {'lat': 37.1500, 'lon': -93.2923},
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Rivercut Golf Course',
                    'addr:city': 'Springfield',
                    'addr:state': 'MO',
                  },
                },
              ],
            }),
            200,
          );
        });

        final service = LocationCourseSearchService(client: mockClient);

        final result = await service.searchByLocationQuery(
          query: 'Springfield, MO',
          radius: SearchRadiusOption.miles15,
        );

        expect(result.fromCache, isFalse);
        expect(result.isStatewide, isFalse);
        expect(result.courses.length, 3);
        expect(result.courses.map((c) => c.name).toList(), [
          'Horton Smith Golf Course',
          'Rivercut Golf Course',
          'Farther Links',
        ]);
        // Fallback state populated from Nominatim when addr:state missing on element
        expect(result.courses.first.locationLabel, 'Springfield, MO');
        expect(
          result.courses[0].distanceMiles!,
          lessThan(result.courses[1].distanceMiles!),
        );
        expect(
          result.courses[1].distanceMiles!,
          lessThan(result.courses[2].distanceMiles!),
        );

        // Repeat query hits cache -> zero additional Overpass calls.
        final cached = await service.searchByLocationQuery(
          query: 'Springfield, MO',
          radius: SearchRadiusOption.miles15,
        );
        expect(cached.fromCache, isTrue);
        expect(cached.courses.length, 3);
        expect(overpassCalls, 1);
      },
    );

    test('uses ISO3166-2 area query for Statewide US state searches', () async {
      String? capturedOverpassQuery;
      final mockClient = MockClient((request) async {
        if (request.url.host == 'nominatim.openstreetmap.org') {
          return http.Response(
            jsonEncode([
              {
                'display_name': 'Missouri, United States',
                'lat': '38.7604815',
                'lon': '-92.5617875',
                'osm_type': 'relation',
                'osm_id': 161638,
                'addresstype': 'state',
                'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
              },
            ]),
            200,
          );
        }

        capturedOverpassQuery = request.bodyFields['data'];
        return http.Response(
          jsonEncode({
            'elements': [
              {
                'type': 'way',
                'id': 2001,
                'center': {'lat': 38.77, 'lon': -92.56},
                'tags': {
                  'leisure': 'golf_course',
                  'name': 'Ozark National',
                  'addr:city': 'Hollister',
                },
              },
            ],
          }),
          200,
        );
      });

      final service = LocationCourseSearchService(client: mockClient);
      final result = await service.searchByLocationQuery(
        query: 'Missouri',
        radius: SearchRadiusOption.statewide,
      );

      expect(result.isStatewide, isTrue);
      expect(capturedOverpassQuery, contains('area["ISO3166-2"="US-MO"]'));
      expect(result.courses.single.name, 'Ozark National');
    });
  });

  group('LocationCourseSearchService - Smart Scorecard Hydration', () {
    const nearby = NearbyGolfCourse(
      osmId: 'way/999',
      name: 'Rivercut Golf Course',
      city: 'Springfield',
      state: 'MO',
      latitude: 37.1255,
      longitude: -93.3388,
      distanceMiles: 4.5,
    );

    test(
      'attaches official tee boxes when CourseApiService finds a match and preserves OSM lat/lng fallback',
      () async {
        final courseApi = CourseApiService(
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/courses/search') {
              return http.Response(
                jsonEncode({
                  'courses': [
                    {
                      'id': 'rivercut-id-1',
                      'club_name': 'Rivercut Golf Course',
                      'course_name': 'Rivercut Golf Course',
                      'city': 'Springfield',
                      'state': 'MO',
                    },
                  ],
                }),
                200,
              );
            }
            if (request.url.path == '/api/v1/courses/rivercut-id-1') {
              return http.Response(
                jsonEncode({
                  'id': 'rivercut-id-1',
                  'club_name': 'Rivercut Golf Course',
                  'course_name': 'Rivercut Golf Course',
                  'city': 'Springfield',
                  'state': 'MO',
                  'tees': [
                    {
                      'tee_key': 'blue-male',
                      'tee_name': 'Blue',
                      'tee_color': 'blue',
                      'gender': 'Male',
                      'yardage': 7066,
                      'par': 72,
                    },
                  ],
                  'holes_data': List.generate(
                    18,
                    (i) => {
                      'number': i + 1,
                      'par': 4,
                      'yardages': {'blue': 400 + i},
                    },
                  ),
                }),
                200,
              );
            }
            return http.Response('Not Found', 404);
          }),
        );

        final locationService = LocationCourseSearchService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );

        final hydrated = await locationService.hydrateNearbyCourse(
          nearby: nearby,
          courseApiService: courseApi,
        );

        expect(hydrated.hasOfficialTees, isTrue);
        expect(hydrated.fallbackNotice, isNull);
        expect(hydrated.course.id, 'rivercut-id-1');
        expect(hydrated.course.allTees.single.teeName, 'Blue');
        // Preserves OSM coordinates since API response omitted lat/lng.
        expect(hydrated.course.location?.latitude, 37.1255);
        expect(hydrated.course.location?.longitude, -93.3388);
      },
    );

    test(
      'falls back cleanly to OSM course with lat/lng when CourseApiService has no match',
      () async {
        final courseApi = CourseApiService(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'courses': []}), 200),
          ),
        );
        final locationService = LocationCourseSearchService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );

        final hydrated = await locationService.hydrateNearbyCourse(
          nearby: nearby,
          courseApiService: courseApi,
        );

        expect(hydrated.hasOfficialTees, isFalse);
        expect(hydrated.fallbackNotice, isNotNull);
        expect(hydrated.course.displayName, 'Rivercut Golf Course');
        expect(hydrated.course.allTees, isEmpty);
        expect(hydrated.course.location?.latitude, 37.1255);
        expect(hydrated.course.location?.longitude, -93.3388);
      },
    );

    test(
      'falls back cleanly to OSM course when CourseApiService is rate-limited (HTTP 429)',
      () async {
        final courseApi = CourseApiService(
          client: MockClient(
            (_) async => http.Response('Rate limit exceeded', 429),
          ),
        );
        final locationService = LocationCourseSearchService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );

        final hydrated = await locationService.hydrateNearbyCourse(
          nearby: nearby,
          courseApiService: courseApi,
        );

        expect(hydrated.hasOfficialTees, isFalse);
        expect(hydrated.fallbackNotice, contains('rate-limited'));
        expect(hydrated.course.displayName, 'Rivercut Golf Course');
        expect(hydrated.course.location?.latitude, 37.1255);
        expect(hydrated.course.location?.longitude, -93.3388);
      },
    );
  });

  group('isLikelyLocationQuery', () {
    test('detects US ZIP codes, US states, and City, ST/State formats', () {
      // US ZIP codes (5-digit and ZIP+4)
      expect(isLikelyLocationQuery('65804'), isTrue);
      expect(isLikelyLocationQuery(' 65804-1234 '), isTrue);

      // Full US state names and 2-letter abbreviations
      expect(isLikelyLocationQuery('Missouri'), isTrue);
      expect(isLikelyLocationQuery('MO'), isTrue);
      expect(isLikelyLocationQuery('New York'), isTrue);
      expect(isLikelyLocationQuery('dc'), isTrue);

      // City, ST / City, State / City, ST ZIP / City, ST, USA
      expect(isLikelyLocationQuery('Springfield, MO'), isTrue);
      expect(isLikelyLocationQuery('Dallas, Texas'), isTrue);
      expect(isLikelyLocationQuery('Springfield, MO 65804'), isTrue);
      expect(isLikelyLocationQuery('Springfield, MO, USA'), isTrue);
      expect(isLikelyLocationQuery('Springfield, 65804'), isTrue);
    });

    test(
      'returns false for course names, bare city names, and blank input',
      () {
        expect(isLikelyLocationQuery(''), isFalse);
        expect(isLikelyLocationQuery('   '), isFalse);
        expect(isLikelyLocationQuery('Pinehurst'), isFalse);
        expect(
          isLikelyLocationQuery('Pinehurst Resort - Course No. 2'),
          isFalse,
        );
        expect(isLikelyLocationQuery('Pebble Beach Golf Links'), isFalse);
        expect(isLikelyLocationQuery('Springfield'), isFalse);
        expect(isLikelyLocationQuery('Hole In'), isFalse);
        expect(isLikelyLocationQuery('Augusta, National'), isFalse);
        expect(isLikelyLocationQuery('1234'), isFalse);
      },
    );
  });

  group('LocationCourseSearchService - searchUnified smart routing', () {
    test(
      'routes location queries directly to OSM and skips CourseApiService',
      () async {
        var courseApiCalls = 0;
        var nominatimCalls = 0;
        var overpassCalls = 0;

        final courseApi = CourseApiService(
          client: MockClient((_) async {
            courseApiCalls++;
            return http.Response(jsonEncode({'courses': []}), 200);
          }),
        );

        final osmClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            nominatimCalls++;
            return http.Response(
              jsonEncode([
                {
                  'display_name': 'Springfield, Missouri, USA',
                  'lat': '37.2090',
                  'lon': '-93.2923',
                  'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
                },
              ]),
              200,
            );
          }
          overpassCalls++;
          return http.Response(
            jsonEncode({
              'elements': [
                {
                  'type': 'way',
                  'id': 3001,
                  'center': {'lat': 37.1300, 'lon': -93.3300},
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Rivercut Golf Course',
                    'addr:city': 'Springfield',
                    'addr:state': 'MO',
                  },
                },
              ],
            }),
            200,
          );
        });

        final locationService = LocationCourseSearchService(client: osmClient);
        final result = await locationService.searchUnified(
          query: 'Springfield, MO',
          radius: SearchRadiusOption.miles15,
          courseApiService: courseApi,
        );

        expect(courseApiCalls, 0);
        expect(nominatimCalls, 1);
        expect(overpassCalls, 1);
        expect(result.source, UnifiedCourseSearchSource.location);
        expect(result.fellBackToLocation, isFalse);
        expect(
          result.locationResult?.courses.single.name,
          'Rivercut Golf Course',
        );
      },
    );

    test(
      'queries CourseApiService first for course names and skips OSM when matches exist',
      () async {
        var courseApiCalls = 0;
        var osmCalls = 0;

        final courseApi = CourseApiService(
          client: MockClient((_) async {
            courseApiCalls++;
            return http.Response(
              jsonEncode({
                'courses': [
                  {
                    'id': 'pinehurst-2',
                    'club_name': 'Pinehurst Resort',
                    'course_name': 'Course No. 2',
                    'city': 'Pinehurst',
                    'state': 'NC',
                  },
                ],
              }),
              200,
            );
          }),
        );

        final locationService = LocationCourseSearchService(
          client: MockClient((_) async {
            osmCalls++;
            return http.Response('[]', 200);
          }),
        );

        final result = await locationService.searchUnified(
          query: 'Pinehurst',
          radius: SearchRadiusOption.miles15,
          courseApiService: courseApi,
        );

        expect(courseApiCalls, 1);
        expect(osmCalls, 0);
        expect(result.source, UnifiedCourseSearchSource.courseApi);
        expect(result.fellBackToLocation, isFalse);
        expect(
          result.apiCourses.single.displayName,
          'Pinehurst Resort - Course No. 2',
        );
      },
    );

    test(
      'falls back to OSM location search when CourseApiService returns 0 results for a bare city name',
      () async {
        var courseApiCalls = 0;
        var nominatimCalls = 0;
        var overpassCalls = 0;

        final courseApi = CourseApiService(
          client: MockClient((_) async {
            courseApiCalls++;
            return http.Response(jsonEncode({'courses': []}), 200);
          }),
        );

        final osmClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            nominatimCalls++;
            return http.Response(
              jsonEncode([
                {
                  'display_name': 'Springfield, Missouri, USA',
                  'lat': '37.2090',
                  'lon': '-93.2923',
                  'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
                },
              ]),
              200,
            );
          }
          overpassCalls++;
          return http.Response(
            jsonEncode({
              'elements': [
                {
                  'type': 'node',
                  'id': 4001,
                  'lat': 37.2200,
                  'lon': -93.2900,
                  'tags': {
                    'leisure': 'golf_course',
                    'name': 'Horton Smith Golf Course',
                    'addr:city': 'Springfield',
                    'addr:state': 'MO',
                  },
                },
              ],
            }),
            200,
          );
        });

        final locationService = LocationCourseSearchService(client: osmClient);
        final result = await locationService.searchUnified(
          query: 'Springfield',
          radius: SearchRadiusOption.miles15,
          courseApiService: courseApi,
        );

        expect(courseApiCalls, 1);
        // 1 for "Springfield golf" + 1 for raw "Springfield" (which warms geocode cache).
        expect(nominatimCalls, 2);
        expect(overpassCalls, 1);
        expect(result.source, UnifiedCourseSearchSource.location);
        expect(result.fellBackToLocation, isTrue);
        expect(result.isDirectNameLookup, isFalse);
        expect(
          result.locationResult?.courses.single.name,
          'Horton Smith Golf Course',
        );
      },
    );

    test(
      'returns empty courseApi result when neither CourseApiService nor Nominatim finds a match',
      () async {
        final courseApi = CourseApiService(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'courses': []}), 200),
          ),
        );
        final locationService = LocationCourseSearchService(
          client: MockClient((_) async => http.Response('[]', 200)),
        );

        final result = await locationService.searchUnified(
          query: 'Nonexistent Secret Golf Club',
          radius: SearchRadiusOption.miles15,
          courseApiService: courseApi,
        );

        expect(result.source, UnifiedCourseSearchSource.courseApi);
        expect(result.apiCourses, isEmpty);
        expect(result.locationResult, isNull);
        expect(result.fellBackToLocation, isFalse);
      },
    );

    test(
      'searchCoursesByName queries Nominatim with golf focus, prioritizes leisure=golf_course, filters non-golf POIs, and caches results',
      () async {
        var nominatimCalls = 0;
        final mockClient = MockClient((request) async {
          nominatimCalls++;
          expect(request.url.host, 'nominatim.openstreetmap.org');
          expect(request.url.queryParameters['format'], 'json');
          expect(request.url.queryParameters['countrycodes'], 'us');
          expect(request.url.queryParameters['addressdetails'], '1');
          expect(request.url.queryParameters['limit'], '10');
          expect(request.url.queryParameters['q'], 'betty allison golf');

          return http.Response(
            jsonEncode([
              // Road should be ignored even if it contains "golf"
              {
                'osm_type': 'way',
                'osm_id': 9001,
                'class': 'highway',
                'type': 'residential',
                'name': 'Betty Allison Golf Road',
                'display_name': 'Betty Allison Golf Road, Springfield, MO',
                'lat': '37.1600',
                'lon': '-93.2600',
              },
              // Generic golf-named building (lower priority than leisure=golf_course)
              {
                'osm_type': 'node',
                'osm_id': 9002,
                'class': 'shop',
                'type': 'sports',
                'name': 'Betty Allison Golf Shop',
                'display_name': 'Betty Allison Golf Shop, Springfield, MO',
                'lat': '37.1610',
                'lon': '-93.2610',
                'address': {
                  'city': 'Springfield',
                  'state': 'Missouri',
                  'ISO3166-2-lvl4': 'US-MO',
                },
              },
              // Explicit leisure=golf_course (highest priority)
              {
                'osm_type': 'way',
                'osm_id': 9003,
                'class': 'leisure',
                'type': 'golf_course',
                'name': 'Betty Allison Golf Course',
                'display_name':
                    'Betty Allison Golf Course, Springfield, Greene County, Missouri, USA',
                'lat': '37.1520',
                'lon': '-93.2550',
                'address': {
                  'city': 'Springfield',
                  'state': 'Missouri',
                  'ISO3166-2-lvl4': 'US-MO',
                },
              },
            ]),
            200,
          );
        });

        final service = LocationCourseSearchService(client: mockClient);
        final courses = await service.searchCoursesByName(
          'betty allison',
          nearLocation: const LatLng(37.2090, -93.2923),
        );

        expect(courses.length, 2);
        expect(courses.first.name, 'Betty Allison Golf Course');
        expect(courses.first.locationLabel, 'Springfield, MO');
        expect(courses.first.distanceMiles, isNotNull);
        expect(courses[1].name, 'Betty Allison Golf Shop');

        // Repeat lookup hits in-memory name search cache.
        final cached = await service.searchCoursesByName(
          '  BETTY ALLISON ',
          nearLocation: const LatLng(37.2090, -93.2923),
        );
        expect(cached.length, 2);
        expect(nominatimCalls, 1);
      },
    );

    test(
      'falls back seamlessly to OSM searchCoursesByName when CourseApiService times out without running Overpass',
      () async {
        var courseApiCalls = 0;
        var overpassCalls = 0;

        final timingOutApi = CourseApiService(
          client: MockClient((_) {
            courseApiCalls++;
            throw TimeoutException('OpenGolfAPI timed out');
          }),
        );

        final osmClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode([
                {
                  'osm_type': 'way',
                  'osm_id': 7701,
                  'class': 'leisure',
                  'type': 'golf_course',
                  'name': 'Betty Allison Golf Course',
                  'display_name':
                      'Betty Allison Golf Course, Springfield, Missouri, USA',
                  'lat': '37.1520',
                  'lon': '-93.2550',
                  'address': {
                    'city': 'Springfield',
                    'state': 'Missouri',
                    'ISO3166-2-lvl4': 'US-MO',
                  },
                },
              ]),
              200,
            );
          }
          overpassCalls++;
          return http.Response(jsonEncode({'elements': []}), 200);
        });

        final locationService = LocationCourseSearchService(client: osmClient);
        final result = await locationService.searchUnified(
          query: 'betty allison',
          radius: SearchRadiusOption.miles15,
          courseApiService: timingOutApi,
        );

        expect(courseApiCalls, 1);
        expect(overpassCalls, 0);
        expect(result.source, UnifiedCourseSearchSource.location);
        expect(result.fellBackToLocation, isTrue);
        expect(result.isDirectNameLookup, isTrue);
        expect(result.courseApiUnavailable, isTrue);
        expect(result.fallbackNotice, 'Showing map search results');
        expect(
          result.locationResult?.courses.single.name,
          'Betty Allison Golf Course',
        );

        // Skipping API lookup during hydration returns immediately with 0 extra API calls.
        final hydrated = await locationService.hydrateNearbyCourse(
          nearby: result.locationResult!.courses.single,
          courseApiService: timingOutApi,
          skipApiLookup: true,
        );
        expect(courseApiCalls, 1);
        expect(hydrated.hasOfficialTees, isFalse);
        expect(hydrated.course.displayName, 'Betty Allison Golf Course');
        expect(hydrated.course.location?.latitude, closeTo(37.1520, 1e-4));
      },
    );

    test(
      'falls back seamlessly to OSM when CourseApiService fails with HTTP 500 or 429',
      () async {
        final serverErrorApi = CourseApiService(
          client: MockClient((_) async => http.Response('Server Error', 503)),
        );
        final osmClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode([
                {
                  'osm_type': 'way',
                  'osm_id': 7702,
                  'class': 'leisure',
                  'type': 'golf_course',
                  'name': 'Rivercut Golf Course',
                  'display_name': 'Rivercut Golf Course, Springfield, MO',
                  'lat': '37.1300',
                  'lon': '-93.3300',
                  'address': {
                    'city': 'Springfield',
                    'state': 'Missouri',
                    'ISO3166-2-lvl4': 'US-MO',
                  },
                },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode({'elements': []}), 200);
        });

        final locationService = LocationCourseSearchService(client: osmClient);
        final result = await locationService.searchUnified(
          query: 'rivercut',
          radius: SearchRadiusOption.miles15,
          courseApiService: serverErrorApi,
        );

        expect(result.source, UnifiedCourseSearchSource.location);
        expect(result.courseApiUnavailable, isTrue);
        expect(result.fallbackNotice, 'Showing map search results');
        expect(
          result.locationResult?.courses.single.name,
          'Rivercut Golf Course',
        );
      },
    );

    test(
      'throws error only when both CourseApiService and OpenStreetMap fail',
      () async {
        final failingApi = CourseApiService(
          client: MockClient((_) => throw TimeoutException('API timed out')),
        );
        final failingOsm = LocationCourseSearchService(
          client: MockClient((_) => throw http.ClientException('Offline')),
        );

        await expectLater(
          () => failingOsm.searchUnified(
            query: 'betty allison',
            radius: SearchRadiusOption.miles15,
            courseApiService: failingApi,
          ),
          throwsA(
            isA<LocationCourseSearchException>().having(
              (e) => e.type,
              'type',
              LocationCourseSearchErrorType.network,
            ),
          ),
        );
      },
    );
  });
}
