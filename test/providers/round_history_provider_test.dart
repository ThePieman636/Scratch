import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/providers/round_history_provider.dart';

void main() {
  group('RoundHistoryNotifier', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('starts with an empty list of rounds', () {
      expect(container.read(roundHistoryProvider), isEmpty);
    });

    test('addRound assigns unique IDs when null and sorts newest first', () {
      final notifier = container.read(roundHistoryProvider.notifier);

      final older = Round(
        courseName: 'Old Course',
        datePlayed: DateTime.utc(2026, 8, 1),
        length: RoundLength.nine,
        holes: const [Hole(number: 1, par: 4, score: 4)],
      );
      final newer = Round(
        courseName: 'New Course',
        datePlayed: DateTime.utc(2026, 8, 15),
        length: RoundLength.eighteen,
        holes: const [Hole(number: 1, par: 4, score: 3)],
      );

      notifier.addRound(older);
      notifier.addRound(newer);

      final history = container.read(roundHistoryProvider);
      expect(history.length, 2);
      expect(history[0].courseName, 'New Course');
      expect(history[1].courseName, 'Old Course');
      expect(history[0].id, isNotNull);
      expect(history[1].id, isNotNull);
      expect(history[0].id, isNot(equals(history[1].id)));
    });

    test('deleteRound removes only the matching round', () {
      final notifier = container.read(roundHistoryProvider.notifier);

      notifier.addRound(
        Round(
          id: 'r1',
          courseName: 'Course A',
          datePlayed: DateTime.utc(2026, 8, 10),
          length: RoundLength.nine,
          holes: const [Hole(number: 1, par: 4, score: 4)],
        ),
      );
      notifier.addRound(
        Round(
          id: 'r2',
          courseName: 'Course B',
          datePlayed: DateTime.utc(2026, 8, 11),
          length: RoundLength.nine,
          holes: const [Hole(number: 1, par: 4, score: 5)],
        ),
      );

      notifier.deleteRound('r2');

      final history = container.read(roundHistoryProvider);
      expect(history.length, 1);
      expect(history.single.id, 'r1');
      expect(history.single.courseName, 'Course A');
    });
  });
}
