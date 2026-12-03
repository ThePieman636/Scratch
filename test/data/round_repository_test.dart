import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/data/round_repository.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/models/shot.dart';

void main() {
  group('Supabase row mapping', () {
    test(
      'roundFromSupabaseRow maps and sorts hole_scores and embedded shots',
      () {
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
          'shots': [
            {
              'id': 'shot-2',
              'round_id': '11111111-1111-1111-1111-111111111111',
              'hole_number': 1,
              'shot_number': 2,
              'club': '7i',
              'start_lat': 33.502,
              'start_lng': -82.020,
              'end_lat': 33.503,
              'end_lng': -82.021,
              'distance_yards': 155,
              'created_at': '2026-08-10T15:35:00.000Z',
            },
            {
              'id': 'shot-1',
              'round_id': '11111111-1111-1111-1111-111111111111',
              'hole_number': 1,
              'shot_number': 1,
              'club': 'Driver',
              'start_lat': 33.500,
              'start_lng': -82.020,
              'end_lat': 33.502,
              'end_lng': -82.020,
              'distance_yards': 260,
              'created_at': '2026-08-10T15:31:00.000Z',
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

        expect(round.shots.length, 2);
        expect(round.shots[0].shotNumber, 1);
        expect(round.shots[0].club, 'Driver');
        expect(round.shots[0].distanceYards, 260);
        expect(round.shots[1].shotNumber, 2);
        expect(round.shots[1].club, '7i');
      },
    );

    test(
      'roundToSupabaseInsert, holeToSupabaseInsert, and shotToSupabaseInsert produce snake_case columns',
      () {
        final createdAt = DateTime.utc(2026, 9, 1, 12, 15);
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
          shots: [
            Shot(
              holeNumber: 3,
              shotNumber: 1,
              club: '8i',
              startLat: 32.900,
              startLng: -117.250,
              endLat: 32.901,
              endLng: -117.251,
              distanceYards: 158,
              createdAt: createdAt,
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

        final shotPayload = shotToSupabaseInsert(
          round.shots.single,
          roundId: 'round-1',
          userId: 'user-1',
        );
        expect(shotPayload, {
          'round_id': 'round-1',
          'user_id': 'user-1',
          'hole_number': 3,
          'shot_number': 1,
          'club': '8i',
          'start_lat': 32.900,
          'start_lng': -117.250,
          'end_lat': 32.901,
          'end_lng': -117.251,
          'distance_yards': 158,
          'created_at': '2026-09-01T12:15:00.000Z',
        });
      },
    );
  });
}
