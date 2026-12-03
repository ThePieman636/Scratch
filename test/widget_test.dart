import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:scratch/data/round_repository.dart';
import 'package:scratch/main.dart';

void main() {
  testWidgets(
    'End-to-end flow: start round, score hole, save to history, view read-only summary, and delete',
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

      // Navigate to NewRoundScreen.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      expect(find.text('New Round'), findsOneWidget);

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
}
