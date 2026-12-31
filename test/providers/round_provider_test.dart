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

    test('addShot and deleteShot track and renumber shots per hole', () {
      final notifier = container.read(roundProvider.notifier);

      notifier.addShot(
        holeNumber: 1,
        club: 'Driver',
        startLat: 36.5685,
        startLng: -121.949,
        endLat: 36.5705,
        endLng: -121.949,
        distanceYards: 245,
      );
      notifier.addShot(
        holeNumber: 1,
        club: '8i',
        startLat: 36.5705,
        startLng: -121.949,
        endLat: 36.5718,
        endLng: -121.949,
        distanceYards: 150,
      );
      notifier.addShot(
        holeNumber: 2,
        club: '7i',
        startLat: 36.5720,
        startLng: -121.949,
        endLat: 36.5734,
        endLng: -121.949,
        distanceYards: 165,
      );

      var round = container.read(roundProvider);
      expect(round.shotsForHole(1).length, 2);
      expect(round.shotsForHole(1)[0].shotNumber, 1);
      expect(round.shotsForHole(1)[1].shotNumber, 2);
      expect(round.shotsForHole(2).single.shotNumber, 1);

      // Delete first shot on hole 1 -> second shot becomes #1; hole 2 untouched.
      notifier.deleteShot(holeNumber: 1, shotNumber: 1);
      round = container.read(roundProvider);
      expect(round.shotsForHole(1).length, 1);
      expect(round.shotsForHole(1).single.shotNumber, 1);
      expect(round.shotsForHole(1).single.club, '8i');
      expect(round.shotsForHole(2).single.club, '7i');

      // Starting a new round clears all tracked shots.
      notifier.startNewRound(courseName: 'Fresh', length: RoundLength.nine);
      expect(container.read(roundProvider).shots, isEmpty);
    });

    test(
      'stepHoleScore jumps to Par on + from 0, Birdie on - from 0, then steps +/-1 clamped 0..20',
      () {
        final notifier = container.read(roundProvider.notifier);
        notifier.startNewRound(
          courseName: 'Step Test',
          length: RoundLength.nine,
          holes: const [
            Hole(number: 1, par: 4, fairwayHit: false),
            Hole(number: 2, par: 3, fairwayHit: null),
          ],
        );

        // Par 4: + from 0 jumps directly to 4 (Par), then + steps to 5.
        notifier.stepHoleScore(0, increment: true);
        expect(container.read(roundProvider).holes[0].score, 4);
        notifier.stepHoleScore(0, increment: true);
        expect(container.read(roundProvider).holes[0].score, 5);

        // Stepping down back to 0 clears the hole score.
        for (var i = 0; i < 5; i++) {
          notifier.stepHoleScore(0, increment: false);
        }
        expect(container.read(roundProvider).holes[0].score, 0);

        // Par 4: - from 0 jumps directly to 3 (Birdie).
        notifier.stepHoleScore(0, increment: false);
        expect(container.read(roundProvider).holes[0].score, 3);

        // Par 3: - from 0 jumps directly to 2 (Birdie).
        notifier.stepHoleScore(1, increment: false);
        expect(container.read(roundProvider).holes[1].score, 2);

        // Clamps upper bound at 20.
        for (var i = 0; i < 25; i++) {
          notifier.stepHoleScore(1, increment: true);
        }
        expect(container.read(roundProvider).holes[1].score, 20);
      },
    );
  });
}
