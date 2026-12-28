import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/services/course_api_service.dart';

void main() {
  group('CourseApiService (OpenGolfAPI)', () {
    test(
      'searchCourses sends Bearer token when API key is provided and parses OpenGolfAPI results',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'courses': [
                {
                  'id': '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
                  'name': 'Pebble Beach Golf Links',
                  'course_name': 'Pebble Beach Golf Links',
                  'city': 'Pebble Beach',
                  'state': 'CA',
                  'latitude': 36.5685,
                  'longitude': -121.949,
                  'par': 72,
                },
                {
                  'id': 'a1b2c3d4',
                  'club_name': 'Pinehurst Resort',
                  'course_name': 'Course No. 2',
                  'city': 'Pinehurst',
                  'state': 'NC',
                },
              ],
              'total': 2,
            }),
            200,
          );
        });

        final service = CourseApiService(
          client: client,
          apiKey: 'ogapi_test_key',
        );
        final results = await service.searchCourses('Pebble Beach');

        expect(capturedRequest.method, 'GET');
        expect(capturedRequest.url.host, 'api.opengolfapi.org');
        expect(capturedRequest.url.path, '/api/v1/courses/search');
        expect(capturedRequest.url.queryParameters['q'], 'Pebble Beach');
        expect(
          capturedRequest.headers[HttpHeaders.authorizationHeader],
          'Bearer ogapi_test_key',
        );

        expect(results.length, 2);
        expect(results[0].id, '40977ee8-33ee-4195-b6a2-99a4ca83c2bc');
        expect(results[0].displayName, 'Pebble Beach Golf Links');
        expect(results[0].location?.displayLabel, 'Pebble Beach, CA');
        expect(results[1].id, 'a1b2c3d4');
        expect(results[1].displayName, 'Pinehurst Resort - Course No. 2');
      },
    );

    test(
      'allows keyless read requests when API key is omitted or blank',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'courses': [
                {
                  'id': '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
                  'course_name': 'Pebble Beach Golf Links',
                  'city': 'Pebble Beach',
                  'state': 'CA',
                },
              ],
            }),
            200,
          );
        });

        final service = CourseApiService(client: client, apiKey: '   ');
        final results = await service.searchCourses('Pebble');

        expect(results.length, 1);
        expect(
          capturedRequest.headers.containsKey(HttpHeaders.authorizationHeader),
          isFalse,
        );
      },
    );

    test('searchCourses skips HTTP call for blank queries', () async {
      var callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        return http.Response('{}', 200);
      });

      final service = CourseApiService(client: client, apiKey: 'ogapi_key');
      final results = await service.searchCourses('   ');

      expect(results, isEmpty);
      expect(callCount, 0);
    });

    test(
      'getCourseById parses OpenGolfAPI tees list and holes_data per-tee yardages',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'id': '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
              'course_name': 'Pebble Beach Golf Links',
              'club_name': 'Pebble Beach Golf Links',
              'city': 'Pebble Beach',
              'state': 'CA',
              'lat': 36.5685,
              'lng': -121.949,
              'par': 72,
              'holes': 18,
              'yardage': 6802,
              'tees': [
                {
                  'tee_key': 'blue-male',
                  'tee_name': 'Blue',
                  'tee_color': 'blue',
                  'gender': 'Male',
                  'course_rating': 74.9,
                  'slope': 144,
                  'par': 72,
                  'yardage': 6802,
                },
                {
                  'tee_key': 'red-female',
                  'tee_name': 'Red',
                  'tee_color': 'red',
                  'gender': 'Female',
                  'course_rating': 71.2,
                  'slope': 129,
                  'par': 72,
                  'yardage': 5198,
                },
              ],
              'holes_data': [
                {
                  'number': 2,
                  'par': 3,
                  'handicap_index': 11,
                  'yardages': {'blue': 178, 'red': 135},
                },
                {
                  'number': 1,
                  'par': 4,
                  'handicap_index': 6,
                  'yardages': {'blue': 378, 'red': 310},
                },
              ],
            }),
            200,
          );
        });

        final service = CourseApiService(client: client, apiKey: 'ogapi_key');
        final course = await service.getCourseById(
          '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
        );

        expect(
          capturedRequest.url.path,
          '/api/v1/courses/40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
        );
        expect(
          capturedRequest.headers[HttpHeaders.authorizationHeader],
          'Bearer ogapi_key',
        );
        expect(course.id, '40977ee8-33ee-4195-b6a2-99a4ca83c2bc');
        expect(course.displayName, 'Pebble Beach Golf Links');
        expect(course.location?.displayLabel, 'Pebble Beach, CA');
        expect(course.maleTees.length, 1);
        expect(course.femaleTees.length, 1);

        final blue = course.maleTees.single;
        expect(blue.teeName, 'Blue');
        expect(blue.totalYards, 6802);
        expect(blue.parTotal, 72);
        expect(blue.slopeRating, 144);

        final holes = blue.toRoundHoles(RoundLength.nine);
        expect(holes.length, 2);
        expect(holes[0].number, 1);
        expect(holes[0].par, 4);
        expect(holes[0].yardage, 378);
        expect(holes[0].fairwayHit, isFalse);
        expect(holes[1].number, 2);
        expect(holes[1].par, 3);
        expect(holes[1].yardage, 178);
        expect(holes[1].fairwayHit, isNull);

        final redHoles = course.femaleTees.single.toRoundHoles(
          RoundLength.nine,
        );
        expect(redHoles[0].yardage, 310);
        expect(redHoles[1].yardage, 135);
      },
    );

    test(
      'synthesizes a Standard tee when holes_data exists without tees',
      () async {
        final client = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'id': 'course-no-tees',
              'course_name': 'Local Pitch & Putt',
              'par': 27,
              'tees': [],
              'holes_data': [
                {'number': 1, 'par': 3},
                {'number': 2, 'par': 3},
              ],
            }),
            200,
          );
        });

        final service = CourseApiService(client: client);
        final course = await service.getCourseById('course-no-tees');

        expect(course.allTees.length, 1);
        expect(course.allTees.single.teeName, 'Standard');
        expect(course.allTees.single.holes.length, 2);
        expect(course.allTees.single.holes.first.par, 3);
      },
    );

    test('throws rateLimited on HTTP 429', () async {
      final client = MockClient(
        (request) async => http.Response('Too Many Requests', 429),
      );
      final service = CourseApiService(client: client, apiKey: 'ogapi_key');

      await expectLater(
        () => service.searchCourses('Pinehurst'),
        throwsA(
          isA<CourseApiException>()
              .having((e) => e.type, 'type', CourseApiErrorType.rateLimited)
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });

    test('throws unauthorized on HTTP 401', () async {
      final client = MockClient(
        (request) async => http.Response('Unauthorized', 401),
      );
      final service = CourseApiService(client: client, apiKey: 'bad_key');

      await expectLater(
        () => service.getCourseById('40977ee8-33ee-4195-b6a2-99a4ca83c2bc'),
        throwsA(
          isA<CourseApiException>().having(
            (e) => e.type,
            'type',
            CourseApiErrorType.unauthorized,
          ),
        ),
      );
    });

    test('throws network on http.ClientException', () async {
      final client = MockClient(
        (request) async => throw http.ClientException('No internet'),
      );
      final service = CourseApiService(client: client);

      await expectLater(
        () => service.searchCourses('Pebble'),
        throwsA(
          isA<CourseApiException>().having(
            (e) => e.type,
            'type',
            CourseApiErrorType.network,
          ),
        ),
      );
    });

    test(
      'uses balanced default timeout and throws network on TimeoutException',
      () async {
        final defaultService = CourseApiService(
          client: MockClient((_) async => http.Response('{}', 200)),
        );
        expect(defaultService.timeout, const Duration(seconds: 9));

        final hangingClient = MockClient(
          (request) => Future<http.Response>.delayed(
            const Duration(milliseconds: 80),
            () => http.Response('{}', 200),
          ),
        );
        final fastTimeoutService = CourseApiService(
          client: hangingClient,
          timeout: const Duration(milliseconds: 10),
        );

        await expectLater(
          () => fastTimeoutService.searchCourses('betty allison'),
          throwsA(
            isA<CourseApiException>()
                .having((e) => e.type, 'type', CourseApiErrorType.network)
                .having((e) => e.message, 'message', contains('timed out')),
          ),
        );
      },
    );

    test('throws invalidResponse on malformed JSON', () async {
      final client = MockClient(
        (request) async => http.Response('not-valid-json', 200),
      );
      final service = CourseApiService(client: client);

      await expectLater(
        () => service.searchCourses('Pebble'),
        throwsA(
          isA<CourseApiException>().having(
            (e) => e.type,
            'type',
            CourseApiErrorType.invalidResponse,
          ),
        ),
      );
    });
  });
}
