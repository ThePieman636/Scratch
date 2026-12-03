import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/services/course_api_service.dart';

void main() {
  group('CourseApiService', () {
    test(
      'searchCourses sends Key auth header and parses course summaries',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'courses': [
                {
                  'id': '7k2m9qb4',
                  'club_name': 'Pebble Beach Golf Links',
                  'course_name': 'Pebble Beach Golf Links',
                  'location': {
                    'city': 'Pebble Beach',
                    'state': 'CA',
                    'country': 'United States',
                  },
                },
                {
                  'id': 42,
                  'club_name': 'Pinehurst Resort',
                  'course_name': 'Course No. 2',
                  'location': {'city': 'Pinehurst', 'state': 'NC'},
                },
              ],
            }),
            200,
          );
        });

        final service = CourseApiService(
          client: client,
          apiKey: 'test_secret_key',
        );
        final results = await service.searchCourses('Pebble Beach');

        expect(capturedRequest.method, 'GET');
        expect(capturedRequest.url.path, '/v1/search');
        expect(
          capturedRequest.url.queryParameters['search_query'],
          'Pebble Beach',
        );
        expect(
          capturedRequest.headers[HttpHeaders.authorizationHeader],
          'Key test_secret_key',
        );

        expect(results.length, 2);
        expect(results[0].id, '7k2m9qb4');
        expect(results[0].displayName, 'Pebble Beach Golf Links');
        expect(results[0].location?.displayLabel, 'Pebble Beach, CA');
        expect(results[1].id, '42');
        expect(results[1].displayName, 'Pinehurst Resort - Course No. 2');
      },
    );

    test('searchCourses skips HTTP call for blank queries', () async {
      var callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        return http.Response('{}', 200);
      });

      final service = CourseApiService(client: client, apiKey: 'test_key');
      final results = await service.searchCourses('   ');

      expect(results, isEmpty);
      expect(callCount, 0);
    });

    test(
      'getCourseById parses tee boxes, hole pars, and yardages (unwrapped response)',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'id': '7k2m9qb4',
              'club_name': 'Murray Golf Club',
              'course_name': 'Course No. 1',
              'location': {'city': 'Murray', 'state': 'KY'},
              'tees': {
                'male': [
                  {
                    'tee_name': 'Blue',
                    'course_rating': 72.1,
                    'slope_rating': 130,
                    'total_yards': 6720,
                    'par_total': 72,
                    'number_of_holes': 2,
                    'holes': [
                      {'par': 4, 'yardage': 415, 'handicap': 5},
                      {'par': 3, 'yardage': 178, 'handicap': 11},
                    ],
                  },
                ],
                'female': [
                  {
                    'tee_name': 'Red',
                    'total_yards': 5400,
                    'par_total': 72,
                    'holes': [
                      {'par': 4, 'yardage': 340},
                      {'par': 3, 'yardage': 135},
                    ],
                  },
                ],
              },
            }),
            200,
          );
        });

        final service = CourseApiService(client: client, apiKey: 'test_key');
        final course = await service.getCourseById('7k2m9qb4');

        expect(capturedRequest.url.path, '/v1/courses/7k2m9qb4');
        expect(
          capturedRequest.headers[HttpHeaders.authorizationHeader],
          'Key test_key',
        );
        expect(course.id, '7k2m9qb4');
        expect(course.displayName, 'Murray Golf Club - Course No. 1');
        expect(course.maleTees.length, 1);
        expect(course.femaleTees.length, 1);

        final blue = course.maleTees.single;
        expect(blue.teeName, 'Blue');
        expect(blue.totalYards, 6720);
        expect(blue.parTotal, 72);

        final holes = blue.toRoundHoles(RoundLength.nine);
        expect(holes.length, 2);
        expect(holes[0].number, 1);
        expect(holes[0].par, 4);
        expect(holes[0].yardage, 415);
        expect(holes[0].fairwayHit, isFalse);
        expect(holes[1].number, 2);
        expect(holes[1].par, 3);
        expect(holes[1].yardage, 178);
        expect(holes[1].fairwayHit, isNull);
      },
    );

    test(
      'getCourseById supports wrapped {"course": ...} responses and numeric IDs',
      () async {
        late http.Request capturedRequest;
        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'course': {
                'id': 99,
                'club_name': 'Augusta National',
                'course_name': 'Augusta National',
                'tees': {
                  'male': [
                    {
                      'tee_name': 'Championship',
                      'holes': [
                        {'par': 4, 'yardage': 445},
                      ],
                    },
                  ],
                },
              },
            }),
            200,
          );
        });

        final service = CourseApiService(client: client, apiKey: 'test_key');
        final course = await service.getCourseById(99);

        expect(capturedRequest.url.path, '/v1/courses/99');
        expect(course.id, '99');
        expect(course.allTees.single.holes.single.yardage, 445);
      },
    );

    test('throws missingApiKey without making an HTTP request', () async {
      var callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        return http.Response('{}', 200);
      });

      final service = CourseApiService(client: client, apiKey: '   ');

      await expectLater(
        () => service.searchCourses('Pebble'),
        throwsA(
          isA<CourseApiException>().having(
            (e) => e.type,
            'type',
            CourseApiErrorType.missingApiKey,
          ),
        ),
      );
      expect(callCount, 0);
    });

    test('throws rateLimited on HTTP 429', () async {
      final client = MockClient(
        (request) async => http.Response('Too Many Requests', 429),
      );
      final service = CourseApiService(client: client, apiKey: 'test_key');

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
        () => service.getCourseById('7k2m9qb4'),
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
      final service = CourseApiService(client: client, apiKey: 'test_key');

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

    test('throws invalidResponse on malformed JSON', () async {
      final client = MockClient(
        (request) async => http.Response('not-valid-json', 200),
      );
      final service = CourseApiService(client: client, apiKey: 'test_key');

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
