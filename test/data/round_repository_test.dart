import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/data/round_repository.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';

void main() {
  group('Supabase row mapping', () {
    test('roundFromSupabaseRow maps and sorts hole_scores by hole_number', () {
      final row = <String, dynamic>{
        'id': '11111111-1111-1111-1111-111111111111',
        'course_name': 'Augusta National',
        'length': 'nine',
        'date_played': '2026-08-10T15:30:00.000Z',
        'hole_scores': [
          {
            'hole_number': 2,
            'par': 3,
            'score': 3,
            'putts': 2,
            'fairway_hit': null,
            'green_in_regulation': true,
          },
          {
            'hole_number': 1,
            'par': 4,
            'score': 5,
            'putts': 2,
            'fairway_hit': true,
            'green_in_regulation': false,
          },
        ],
      };

      final round = roundFromSupabaseRow(row);

      expect(round.id, '11111111-1111-1111-1111-111111111111');
      expect(round.courseName, 'Augusta National');
      expect(round.length, RoundLength.nine);
      expect(round.datePlayed, DateTime.utc(2026, 8, 10, 15, 30));
      expect(round.holes.length, 2);
      expect(round.holes[0].number, 1);
      expect(round.holes[0].fairwayHit, isTrue);
      expect(round.holes[1].number, 2);
      expect(round.holes[1].fairwayHit, isNull);
    });

    test(
      'roundToSupabaseInsert and holeToSupabaseInsert produce snake_case columns',
      () {
        final round = Round(
          courseName: 'Torrey Pines',
          datePlayed: DateTime.utc(2026, 9, 1, 12, 0),
          length: RoundLength.eighteen,
          holes: const [
            Hole(
              number: 3,
              par: 3,
              score: 2,
              putts: 1,
              fairwayHit: null,
              greenInRegulation: true,
            ),
          ],
        );

        final roundPayload = roundToSupabaseInsert(round, userId: 'user-1');
        expect(roundPayload.containsKey('id'), isFalse);
        expect(roundPayload['user_id'], 'user-1');
        expect(roundPayload['course_name'], 'Torrey Pines');
        expect(roundPayload['length'], 'eighteen');
        expect(roundPayload['date_played'], '2026-09-01T12:00:00.000Z');

        final holePayload = holeToSupabaseInsert(
          round.holes.single,
          roundId: 'round-1',
          userId: 'user-1',
        );
        expect(holePayload, {
          'round_id': 'round-1',
          'user_id': 'user-1',
          'hole_number': 3,
          'par': 3,
          'score': 2,
          'putts': 1,
          'fairway_hit': null,
          'green_in_regulation': true,
        });
      },
    );
  });
}
