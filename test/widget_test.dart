import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:scratch/data/round_repository.dart';
import 'package:scratch/main.dart';
import 'package:scratch/services/course_api_service.dart';

void main() {
  testWidgets(
    'Custom course flow: start round, score hole, save to history, view read-only summary, and delete',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on HomeScreen with empty state.
      expect(find.text('Scratch'), findsOneWidget);
      expect(find.text('No rounds yet'), findsOneWidget);
      expect(find.text('Start New Round'), findsOneWidget);

      // Navigate to NewRoundScreen and switch to Custom Course mode.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      expect(find.text('New Round'), findsOneWidget);
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();

      // Empty course name triggers validation error.
      await tester.tap(find.text('Start Round'));
      await tester.pump();
      expect(find.text('Please enter a course name'), findsOneWidget);

      // Enter course name, choose 9 Holes, and start round.
      await tester.enterText(find.byType(TextFormField), 'Pebble Beach');
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Now on ScorecardScreen for Hole 1 (Par 4).
      expect(find.text('Pebble Beach'), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.text('1 / 9'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);

      // Decrementing at 0 stays clamped at 0.
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await tester.pump();
      expect(find.text('0'), findsOneWidget);

      // Enter a score of 5 (+1 on Par 4).
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byIcon(Icons.add_circle_outline));
        await tester.pump();
      }
      expect(find.text('5'), findsOneWidget);

      // Finish round -> active SummaryScreen shows Save & Done.
      await tester.tap(find.text('Finish Round'));
      await tester.pumpAndSettle();
      expect(find.text('Round Summary'), findsOneWidget);
      expect(find.text('Total: 5 (+1)'), findsOneWidget);
      expect(find.text('Save & Done'), findsOneWidget);

      // Save & Done returns to HomeScreen and displays the saved round.
      await tester.tap(find.text('Save & Done'));
      await tester.pumpAndSettle();
      expect(find.text('No rounds yet'), findsNothing);
      expect(find.text('Pebble Beach'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);

      // Tapping the saved round opens SummaryScreen in read-only mode.
      await tester.tap(find.text('Pebble Beach'));
      await tester.pumpAndSettle();
      expect(find.text('Round Summary'), findsOneWidget);
      expect(find.text('Total: 5 (+1)'), findsOneWidget);
      expect(find.text('Save & Done'), findsNothing);

      // Return to HomeScreen and delete the saved round.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Pebble Beach'), findsNothing);
      expect(find.text('No rounds yet'), findsOneWidget);
    },
  );

  testWidgets(
    'Course search flow: explicit Search button, tee selection, and pre-filled par/yardage',
    (WidgetTester tester) async {
      var searchCalls = 0;
      var detailCalls = 0;

      final mockClient = MockClient((request) async {
        if (request.url.path == '/v1/search') {
          searchCalls++;
          return http.Response(
            jsonEncode({
              'courses': [
                {
                  'id': '7k2m9qb4',
                  'club_name': 'Pinehurst Resort',
                  'course_name': 'Course No. 2',
                  'location': {'city': 'Pinehurst', 'state': 'NC'},
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/courses/7k2m9qb4') {
          detailCalls++;
          return http.Response(
            jsonEncode({
              'id': '7k2m9qb4',
              'club_name': 'Pinehurst Resort',
              'course_name': 'Course No. 2',
              'location': {'city': 'Pinehurst', 'state': 'NC'},
              'tees': {
                'male': [
                  {
                    'tee_name': 'Blue',
                    'total_yards': 6950,
                    'par_total': 70,
                    'holes': List.generate(
                      18,
                      (i) => {'par': i == 0 ? 5 : 4, 'yardage': 510 - i},
                    ),
                  },
                  {
                    'tee_name': 'White',
                    'total_yards': 6320,
                    'par_total': 70,
                    'holes': List.generate(
                      18,
                      (i) => {'par': i == 0 ? 4 : 4, 'yardage': 395 - i},
                    ),
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            courseApiServiceProvider.overrideWithValue(
              CourseApiService(client: mockClient, apiKey: 'test_key'),
            ),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();

      // Typing does NOT fire API calls automatically.
      await tester.enterText(find.byType(TextField), 'Pinehurst');
      await tester.pump();
      expect(searchCalls, 0);

      // Tapping explicit Search button triggers one API call.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(searchCalls, 1);
      expect(find.text('Pinehurst Resort - Course No. 2'), findsOneWidget);
      expect(find.text('Pinehurst, NC'), findsOneWidget);

      // Selecting the course fetches tee boxes.
      await tester.tap(find.text('Pinehurst Resort - Course No. 2'));
      await tester.pumpAndSettle();
      expect(detailCalls, 1);
      expect(find.textContaining('Blue'), findsOneWidget);
      expect(find.textContaining('White'), findsOneWidget);

      // Pick White tees and 9 Holes, then start round.
      await tester.tap(find.textContaining('White'));
      await tester.pump();
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Scorecard displays real course name, 9-hole length, and White tee hole 1 par/yardage.
      expect(find.text('Pinehurst Resort - Course No. 2'), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.text('Par 4 • 395 yds'), findsOneWidget);
      expect(find.text('1 / 9'), findsOneWidget);
    },
  );
}
