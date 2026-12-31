import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/user_club.dart';
import 'package:scratch/utils/caddie_planner.dart';

void main() {
  final fullBag = <UserClub>[
    UserClub(
      id: 'd',
      name: 'Driver',
      category: ClubCategory.wood,
      sortOrder: 10,
      targetYardage: 250,
    ),
    UserClub(
      id: '5w',
      name: '5W',
      category: ClubCategory.wood,
      sortOrder: 30,
      targetYardage: 215,
    ),
    UserClub(
      id: '5i',
      name: '5i',
      category: ClubCategory.iron,
      sortOrder: 100,
      targetYardage: 185,
    ),
    UserClub(
      id: '7i',
      name: '7i',
      category: ClubCategory.iron,
      sortOrder: 120,
      targetYardage: 160,
    ),
    UserClub(
      id: '9i',
      name: '9i',
      category: ClubCategory.iron,
      sortOrder: 140,
      targetYardage: 135,
    ),
    UserClub(
      id: 'pw',
      name: 'PW',
      category: ClubCategory.wedge,
      sortOrder: 150,
      targetYardage: 110,
    ),
    UserClub(
      id: 'sw',
      name: 'SW',
      category: ClubCategory.wedge,
      sortOrder: 170,
      targetYardage: 85,
    ),
    UserClub(
      id: 'putter',
      name: 'Putter',
      category: ClubCategory.putter,
      sortOrder: 190,
      targetYardage: 158,
    ),
  ];

  group('CaddiePlanner', () {
    test(
      'matchClub uses playsLikeYards when available, falls back to actualYards, and labels short pitches & layups',
      () {
        // Actual 145y playing 158y -> matches 7i (160y), ignores Putter (158y).
        final playsLikeMatch = CaddiePlanner.matchClub(
          actualYards: 145,
          playsLikeYards: 158,
          clubs: fullBag,
        );
        expect(playsLikeMatch, isNotNull);
        expect(playsLikeMatch!.club?.name, '7i');
        expect(playsLikeMatch.label, '7i');

        // Without playsLike -> actual 137y matches 9i (135y).
        final actualMatch = CaddiePlanner.matchClub(
          actualYards: 137,
          clubs: fullBag,
        );
        expect(actualMatch!.label, '9i');

        // Short shot (45y, well below 85y SW) -> labeled Pitch.
        final shortPitch = CaddiePlanner.matchClub(
          actualYards: 45,
          clubs: fullBag,
        );
        expect(shortPitch!.isShortPitch, isTrue);
        expect(shortPitch.label, 'Pitch');

        // Out-of-range shot (310y, beyond 250y Driver) -> labeled Layup.
        final outOfRange = CaddiePlanner.matchClub(
          actualYards: 310,
          clubs: fullBag,
        );
        expect(outOfRange!.isBeyondBag, isTrue);
        expect(outOfRange.label, 'Layup');
      },
    );

    test(
      'planHole recommends Direct 1-shot plan when green is within single-club reach',
      () {
        final plan = CaddiePlanner.planHole(
          actualYards: 148,
          playsLikeYards: 158,
          clubs: fullBag,
        );

        expect(plan.hasYardagedClubs, isTrue);
        expect(plan.isDirect, isTrue);
        expect(plan.options.length, 1);
        expect(plan.options.first.type, CaddiePlanOptionType.direct);
        expect(plan.options.first.summary, '7i · Plays 158y');
        expect(plan.options.first.layupCarryYards, isNull);
      },
    );

    test(
      'planHole produces Aggressive vs Smart Layup 2-shot plans honoring preferredApproachYards',
      () {
        // 323y Par 4 with preferred approach = 100y:
        // Aggressive: Driver (250y) -> 73y (SW)
        // Smart Layup: 5W (215y) -> 108y (PW, only 8y from 100y preferred!)
        final plan100 = CaddiePlanner.planHole(
          actualYards: 323,
          clubs: fullBag,
          preferredApproachYards: 100,
        );

        expect(plan100.hasYardagedClubs, isTrue);
        expect(plan100.isDirect, isFalse);
        expect(plan100.options.length, 2);

        final aggressive = plan100.options.first;
        expect(aggressive.type, CaddiePlanOptionType.aggressive);
        expect(aggressive.layupCarryYards, 250);
        expect(aggressive.remainingApproachYards, 73);
        expect(aggressive.summary, 'Driver (250y) → SW (73y)');

        final smart = plan100.options[1];
        expect(smart.type, CaddiePlanOptionType.smartLayup);
        expect(smart.layupCarryYards, 215);
        expect(smart.remainingApproachYards, 108);
        expect(smart.summary, '5W (215y) → PW (108y)');

        // With preferredApproachYards = 120y on a 305y Par 4:
        // Smart Layup prefers 5i (185y) -> 120y (exact match!)
        final plan120 = CaddiePlanner.planHole(
          actualYards: 305,
          clubs: fullBag,
          preferredApproachYards: 120,
        );
        final smart120 = plan120.options.firstWhere(
          (o) => o.type == CaddiePlanOptionType.smartLayup,
        );
        expect(smart120.layupCarryYards, 185);
        expect(smart120.remainingApproachYards, 120);
      },
    );

    test('handles empty bag or clubs without saved yardages gracefully', () {
      final emptyPlan = CaddiePlanner.planHole(
        actualYards: 380,
        clubs: const <UserClub>[],
      );
      expect(emptyPlan.hasYardagedClubs, isFalse);
      expect(emptyPlan.options, isEmpty);

      final unyardagedBag = <UserClub>[
        UserClub(
          id: 'u1',
          name: 'Driver',
          category: ClubCategory.wood,
          sortOrder: 10,
        ),
      ];
      final unsetPlan = CaddiePlanner.planHole(
        actualYards: 380,
        clubs: unyardagedBag,
      );
      expect(unsetPlan.hasYardagedClubs, isFalse);
      expect(unsetPlan.options, isEmpty);
    });
  });
}
