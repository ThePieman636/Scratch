import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/data/round_repository.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/providers/round_history_provider.dart';

void main() {
  group('RoundHistoryNotifier', () {
    late InMemoryRoundRepository repository;
    late ProviderContainer container;

    setUp(() {
      repository = InMemoryRoundRepository();
      container = ProviderContainer(
        overrides: [roundRepositoryProvider.overrideWithValue(repository)],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('loads initial rounds from repository on startup', () async {
      final seededRepo = InMemoryRoundRepository(
        initialRounds: [
          Round(
            id: 'r-older',
            courseName: 'Old Course',
            datePlayed: DateTime.utc(2026, 8, 1),
            length: RoundLength.nine,
            holes: const [Hole(number: 1, par: 4, score: 4)],
          ),
          Round(
            id: 'r-newer',
            courseName: 'New Course',
            datePlayed: DateTime.utc(2026, 8, 15),
            length: RoundLength.eighteen,
            holes: const [Hole(number: 1, par: 4, score: 3)],
          ),
        ],
      );
      final seededContainer = ProviderContainer(
        overrides: [roundRepositoryProvider.overrideWithValue(seededRepo)],
      );
      addTearDown(seededContainer.dispose);

      final history = await seededContainer.read(roundHistoryProvider.future);
      expect(history.length, 2);
      expect(history[0].id, 'r-newer');
      expect(history[1].id, 'r-older');
    });

    test('addRound persists with unique IDs and sorts newest first', () async {
      await container.read(roundHistoryProvider.future);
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

      await notifier.addRound(older);
      await notifier.addRound(newer);

      final history = container.read(roundHistoryProvider).requireValue;
      expect(history.length, 2);
      expect(history[0].courseName, 'New Course');
      expect(history[1].courseName, 'Old Course');
      expect(history[0].id, isNotNull);
      expect(history[1].id, isNotNull);
      expect(history[0].id, isNot(equals(history[1].id)));
      expect((await repository.fetchRounds()).length, 2);
    });

    test('deleteRound removes round from state and repository', () async {
      await container.read(roundHistoryProvider.future);
      final notifier = container.read(roundHistoryProvider.notifier);

      await notifier.addRound(
        Round(
          id: 'r1',
          courseName: 'Course A',
          datePlayed: DateTime.utc(2026, 8, 10),
          length: RoundLength.nine,
          holes: const [Hole(number: 1, par: 4, score: 4)],
        ),
      );
      await notifier.addRound(
        Round(
          id: 'r2',
          courseName: 'Course B',
          datePlayed: DateTime.utc(2026, 8, 11),
          length: RoundLength.nine,
          holes: const [Hole(number: 1, par: 4, score: 5)],
        ),
      );

      await notifier.deleteRound('r2');

      final history = container.read(roundHistoryProvider).requireValue;
      expect(history.length, 1);
      expect(history.single.id, 'r1');
      expect(history.single.courseName, 'Course A');
      expect((await repository.fetchRounds()).single.id, 'r1');
    });
  });
}
