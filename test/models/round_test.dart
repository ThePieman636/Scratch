import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';

void main() {
  group('Round', () {
    test('copyWith updates id, courseName, datePlayed, length, and holes', () {
      final initialDate = DateTime.utc(2026, 8, 10, 14, 30);
      final updatedDate = DateTime.utc(2026, 8, 11, 9, 0);
      final round = Round(
        id: 'round-1',
        courseName: 'Pebble Beach',
        datePlayed: initialDate,
        length: RoundLength.eighteen,
        holes: const [Hole(number: 1, par: 4)],
      );

      final updated = round.copyWith(
        id: 'round-2',
        courseName: 'St Andrews',
        datePlayed: updatedDate,
        length: RoundLength.nine,
        holes: const [Hole(number: 1, par: 5, score: 4)],
      );

      expect(updated.id, 'round-2');
      expect(updated.courseName, 'St Andrews');
      expect(updated.datePlayed, updatedDate);
      expect(updated.length, RoundLength.nine);
      expect(updated.holes.single.score, 4);
    });

    test('toJson and fromJson round-trip preserves all fields', () {
      final playedAt = DateTime.utc(2026, 8, 10, 15, 45);
      final round = Round(
        id: 'abc-123',
        courseName: 'Augusta National',
        datePlayed: playedAt,
        length: RoundLength.nine,
        holes: const [
          Hole(
            number: 1,
            par: 4,
            score: 4,
            putts: 2,
            fairwayHit: true,
            greenInRegulation: true,
          ),
          Hole(
            number: 2,
            par: 3,
            score: 2,
            putts: 1,
            fairwayHit: null,
            greenInRegulation: true,
          ),
        ],
      );

      final restored = Round.fromJson(round.toJson());

      expect(restored.id, 'abc-123');
      expect(restored.courseName, 'Augusta National');
      expect(restored.datePlayed, playedAt);
      expect(restored.length, RoundLength.nine);
      expect(restored.holes.length, 2);
      expect(restored.holes[0].fairwayHit, isTrue);
      expect(restored.holes[1].fairwayHit, isNull);
    });

    test('computed getters calculate stats accurately', () {
      final round = Round(
        courseName: 'Test Course',
        length: RoundLength.nine,
        holes: const [
          // Played par 4: bogey (+1), fairway hit, no GIR, 2 putts
          Hole(
            number: 1,
            par: 4,
            score: 5,
            putts: 2,
            fairwayHit: true,
            greenInRegulation: false,
          ),
          // Played par 3: birdie (-1), fairwayHit accidentally true should still be excluded
          Hole(
            number: 2,
            par: 3,
            score: 2,
            putts: 1,
            fairwayHit: true,
            greenInRegulation: true,
          ),
          // Played par 5: par (0), fairway missed, GIR, 2 putts
          Hole(
            number: 3,
            par: 5,
            score: 5,
            putts: 2,
            fairwayHit: false,
            greenInRegulation: true,
          ),
          // Unplayed par 4: score == 0, should NOT affect scoreToPar
          Hole(
            number: 4,
            par: 4,
            score: 0,
            putts: 0,
            fairwayHit: null,
            greenInRegulation: false,
          ),
        ],
      );

      expect(round.totalScore, 12);
      expect(round.scoreToPar, 0); // (+1) + (-1) + (0), ignoring score == 0
      expect(round.totalPutts, 5);
      expect(round.greensInRegulation, 2);
      expect(round.fairwaysHit, 1); // Only hole 1 (par 3 excluded)
    });
  });
}
