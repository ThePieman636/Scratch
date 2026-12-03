import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/providers/round_provider.dart';

void main() {
  group('RoundNotifier', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('changeScore increments and clamps at 0', () {
      final notifier = container.read(roundProvider.notifier);

      notifier.changeScore(0, -1);
      expect(container.read(roundProvider).holes[0].score, 0);

      notifier.changeScore(0, 4);
      expect(container.read(roundProvider).holes[0].score, 4);

      notifier.changeScore(0, -10);
      expect(container.read(roundProvider).holes[0].score, 0);
    });

    test('changePutts increments and clamps at 0', () {
      final notifier = container.read(roundProvider.notifier);

      notifier.changePutts(0, -1);
      expect(container.read(roundProvider).holes[0].putts, 0);

      notifier.changePutts(0, 2);
      expect(container.read(roundProvider).holes[0].putts, 2);
      expect(container.read(roundProvider).totalPutts, 2);

      notifier.changePutts(0, -5);
      expect(container.read(roundProvider).holes[0].putts, 0);
    });

    test('toggleFairwayHit toggles Par 4/5 and ignores Par 3', () {
      final notifier = container.read(roundProvider.notifier);
      final initialRound = container.read(roundProvider);

      // Hole index 0 is Par 4
      expect(initialRound.holes[0].par, 4);
      expect(initialRound.holes[0].fairwayHit, isFalse);

      notifier.toggleFairwayHit(0);
      expect(container.read(roundProvider).holes[0].fairwayHit, isTrue);

      notifier.toggleFairwayHit(0);
      expect(container.read(roundProvider).holes[0].fairwayHit, isFalse);

      // Hole index 2 is Par 3
      expect(initialRound.holes[2].par, 3);
      expect(initialRound.holes[2].fairwayHit, isNull);

      notifier.toggleFairwayHit(2);
      expect(container.read(roundProvider).holes[2].fairwayHit, isNull);
    });

    test('startNewRound resets state for 9-hole and 18-hole rounds', () {
      final notifier = container.read(roundProvider.notifier);

      notifier.changeScore(0, 5);
      notifier.startNewRound(
        courseName: 'Torrey Pines',
        length: RoundLength.nine,
      );

      final nineHoleRound = container.read(roundProvider);
      expect(nineHoleRound.id, isNull);
      expect(nineHoleRound.courseName, 'Torrey Pines');
      expect(nineHoleRound.length, RoundLength.nine);
      expect(nineHoleRound.holes.length, 9);
      expect(nineHoleRound.totalScore, 0);
      expect(nineHoleRound.holes[2].fairwayHit, isNull); // Par 3

      notifier.startNewRound(
        courseName: 'Bethpage Black',
        length: RoundLength.eighteen,
      );

      final eighteenHoleRound = container.read(roundProvider);
      expect(eighteenHoleRound.courseName, 'Bethpage Black');
      expect(eighteenHoleRound.length, RoundLength.eighteen);
      expect(eighteenHoleRound.holes.length, 18);
      expect(eighteenHoleRound.totalScore, 0);
    });

    test('startNewRound uses provided course holes with yardages', () {
      final notifier = container.read(roundProvider.notifier);
      const customHoles = [
        Hole(number: 1, par: 5, yardage: 540, fairwayHit: false),
        Hole(number: 2, par: 3, yardage: 192, fairwayHit: null),
      ];

      notifier.startNewRound(
        courseName: 'Pinehurst No. 2',
        length: RoundLength.nine,
        holes: customHoles,
      );

      final round = container.read(roundProvider);
      expect(round.courseName, 'Pinehurst No. 2');
      expect(round.holes.length, 2);
      expect(round.holes[0].par, 5);
      expect(round.holes[0].yardage, 540);
      expect(round.holes[1].par, 3);
      expect(round.holes[1].yardage, 192);
      expect(round.holes[1].fairwayHit, isNull);
    });
  });
}
