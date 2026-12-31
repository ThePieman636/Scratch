import 'dart:math' as math;

import '../models/user_club.dart';

/// Default distance (in yards) players prefer to leave for a full approach shot.
const int defaultPreferredApproachYards = 100;

/// Preset choices offered in My Bag for Preferred Approach Distance.
const List<int> preferredApproachPresets = <int>[80, 90, 100, 110, 120];

/// Result of matching a target distance against a golfer's My Bag clubs.
class CaddieClubMatch {
  /// Matched club from My Bag, or `null` for generic short pitches / layups.
  final UserClub? club;

  /// Compact display label (e.g., `7i`, `PW`, `Pitch`, `Layup`).
  final String label;

  /// Effective distance in yards that was matched.
  final int targetYards;

  /// True when the shot is notably shorter than the shortest full club in bag.
  final bool isShortPitch;

  /// True when the shot exceeds the longest club in the bag beyond tolerance.
  final bool isBeyondBag;

  const CaddieClubMatch({
    required this.club,
    required this.label,
    required this.targetYards,
    this.isShortPitch = false,
    this.isBeyondBag = false,
  });
}

/// Single shot step within a multi-shot Pocket Caddie strategy.
class CaddieShotStep {
  final String clubLabel;
  final UserClub? club;
  final int yards;

  const CaddieShotStep({
    required this.clubLabel,
    this.club,
    required this.yards,
  });

  String get formatted => '$clubLabel (${yards}y)';
}

/// Type of Pocket Caddie hole strategy option.
enum CaddiePlanOptionType { direct, aggressive, smartLayup }

/// Actionable strategy option shown in the Pocket Caddie overlay.
class CaddiePlanOption {
  final CaddiePlanOptionType type;
  final String title;
  final String summary;
  final List<CaddieShotStep> steps;

  /// Carry distance in yards along the origin -> green line where tapping this
  /// plan should place the target reticle (`null` for direct 1-shot plans).
  final int? layupCarryYards;

  /// Remaining approach distance in yards after the tee shot (`null` for 1-shot).
  final int? remainingApproachYards;

  const CaddiePlanOption({
    required this.type,
    required this.title,
    required this.summary,
    required this.steps,
    this.layupCarryYards,
    this.remainingApproachYards,
  });

  bool get isTwoShotPlan => layupCarryYards != null && steps.length >= 2;
}

/// Complete Pocket Caddie recommendation set for the current hole.
class CaddieHolePlan {
  /// Effective distance used for planning (plays-like if available, else actual).
  final int effectiveYards;

  /// Raw straight-line hole distance.
  final int actualYards;

  /// Whether [effectiveYards] incorporates Plays Like adjustments.
  final bool usesPlaysLike;

  /// Golfer's preferred full-approach distance in yards.
  final int preferredApproachYards;

  /// Whether the user has at least one non-putter club with a saved target yardage.
  final bool hasYardagedClubs;

  /// Recommended strategy options (empty when [hasYardagedClubs] is false).
  final List<CaddiePlanOption> options;

  const CaddieHolePlan({
    required this.effectiveYards,
    required this.actualYards,
    required this.usesPlaysLike,
    required this.preferredApproachYards,
    required this.hasYardagedClubs,
    required this.options,
  });

  bool get isDirect =>
      options.length == 1 && options.first.type == CaddiePlanOptionType.direct;
}

/// Pure-Dart Pocket Caddie club matcher and 1-shot / 2-shot strategy planner.
class CaddiePlanner {
  /// Default maximum tolerance (yards) when matching a club for reticle badges.
  static const int defaultMatchToleranceYards = 18;

  /// Margin above a golfer's longest club still considered reachable in 1 shot.
  static const int directShotReachMarginYards = 10;

  /// Minimum remaining approach yards preferred for a smart layup.
  static const int minSmartApproachYards = 40;

  /// Returns non-putter clubs with positive saved target yardages, sorted from
  /// longest carry to shortest carry.
  static List<UserClub> yardagedClubsDescending(List<UserClub> clubs) {
    final valid = clubs
        .where(
          (club) =>
              club.category != ClubCategory.putter &&
              club.targetYardage != null &&
              club.targetYardage! > 0,
        )
        .toList();
    valid.sort((a, b) {
      final byYards = b.targetYardage!.compareTo(a.targetYardage!);
      if (byYards != 0) return byYards;
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return valid;
  }

  /// Matches the best club from [clubs] for [targetYards] (preferring
  /// [playsLikeYards] when provided).
  ///
  /// - Returns `null` when the user has no yardaged non-putter clubs or distance <= 0.
  /// - Labels shots well below the shortest wedge as `Pitch` (`isShortPitch: true`).
  /// - Labels shots well beyond the longest club as `Layup` (`isBeyondBag: true`).
  static CaddieClubMatch? matchClub({
    required int actualYards,
    int? playsLikeYards,
    required List<UserClub> clubs,
    int maxToleranceYards = defaultMatchToleranceYards,
  }) {
    final effectiveYards = playsLikeYards ?? actualYards;
    if (effectiveYards <= 0) return null;

    final sorted = yardagedClubsDescending(clubs);
    if (sorted.isEmpty) return null;

    final longest = sorted.first;
    final shortest = sorted.last;

    // Shot is much shorter than the golfer's shortest full wedge -> short pitch.
    if (effectiveYards < shortest.targetYardage! - maxToleranceYards) {
      return CaddieClubMatch(
        club: shortest,
        label: 'Pitch',
        targetYards: effectiveYards,
        isShortPitch: true,
      );
    }

    // Shot is beyond the golfer's longest club outside reasonable reach -> layup.
    if (effectiveYards > longest.targetYardage! + maxToleranceYards) {
      return CaddieClubMatch(
        club: null,
        label: 'Layup',
        targetYards: effectiveYards,
        isBeyondBag: true,
      );
    }

    UserClub? bestClub;
    int? bestDelta;
    for (final club in sorted) {
      final delta = (club.targetYardage! - effectiveYards).abs();
      if (bestClub == null || delta < bestDelta!) {
        bestClub = club;
        bestDelta = delta;
      } else if (delta == bestDelta) {
        // Tie-break toward slightly more club (longer carry).
        if (club.targetYardage! > bestClub.targetYardage!) {
          bestClub = club;
        }
      }
    }

    if (bestClub == null) return null;
    if (bestDelta! > maxToleranceYards) {
      // Target falls inside a wide gap between two clubs — still return closest
      // when within the bag's min..max span.
      return CaddieClubMatch(
        club: bestClub,
        label: bestClub.name,
        targetYards: effectiveYards,
      );
    }

    return CaddieClubMatch(
      club: bestClub,
      label: bestClub.name,
      targetYards: effectiveYards,
    );
  }

  /// Generates Pocket Caddie 1-shot (Direct) or 2-shot (Aggressive vs. Smart
  /// Layup) strategy recommendations for a hole.
  static CaddieHolePlan planHole({
    required int actualYards,
    int? playsLikeYards,
    required List<UserClub> clubs,
    int preferredApproachYards = defaultPreferredApproachYards,
  }) {
    final usesPlaysLike = playsLikeYards != null;
    final effectiveYards = playsLikeYards ?? actualYards;
    final sorted = yardagedClubsDescending(clubs);

    if (sorted.isEmpty || effectiveYards <= 0) {
      return CaddieHolePlan(
        effectiveYards: math.max(0, effectiveYards),
        actualYards: math.max(0, actualYards),
        usesPlaysLike: usesPlaysLike,
        preferredApproachYards: preferredApproachYards,
        hasYardagedClubs: false,
        options: const <CaddiePlanOption>[],
      );
    }

    final longest = sorted.first;

    // Case 1: Green is within single-club range -> Direct / 1-Shot plan.
    if (effectiveYards <= longest.targetYardage! + directShotReachMarginYards) {
      final matched = matchClub(
        actualYards: actualYards,
        playsLikeYards: playsLikeYards,
        clubs: sorted,
      );
      final label = matched?.label ?? longest.name;
      final distancePrefix = usesPlaysLike ? 'Plays ' : '';
      final step = CaddieShotStep(
        clubLabel: label,
        club: matched?.club ?? longest,
        yards: effectiveYards,
      );
      return CaddieHolePlan(
        effectiveYards: effectiveYards,
        actualYards: actualYards,
        usesPlaysLike: usesPlaysLike,
        preferredApproachYards: preferredApproachYards,
        hasYardagedClubs: true,
        options: <CaddiePlanOption>[
          CaddiePlanOption(
            type: CaddiePlanOptionType.direct,
            title: 'Direct',
            summary: '$label · $distancePrefix${effectiveYards}y',
            steps: <CaddieShotStep>[step],
          ),
        ],
      );
    }

    // Case 2: Hole exceeds single-club range -> Aggressive & Smart Layup (2-Shot Plans).
    final aggressiveTeeClub = _pickAggressiveTeeClub(
      holeYards: effectiveYards,
      sortedClubs: sorted,
    );
    final aggressiveCarry = aggressiveTeeClub.targetYardage!;
    final aggressiveRemaining = math.max(0, effectiveYards - aggressiveCarry);
    final aggressiveApproach = _formatApproachStep(
      remainingYards: aggressiveRemaining,
      sortedClubs: sorted,
    );
    final aggressiveSteps = <CaddieShotStep>[
      CaddieShotStep(
        clubLabel: aggressiveTeeClub.name,
        club: aggressiveTeeClub,
        yards: aggressiveCarry,
      ),
      aggressiveApproach,
    ];
    final aggressiveOption = CaddiePlanOption(
      type: CaddiePlanOptionType.aggressive,
      title: 'Aggressive',
      summary:
          '${aggressiveSteps[0].formatted} → ${aggressiveSteps[1].formatted}',
      steps: aggressiveSteps,
      layupCarryYards: aggressiveCarry,
      remainingApproachYards: aggressiveRemaining,
    );

    final smartTeeClub = _pickSmartLayupTeeClub(
      holeYards: effectiveYards,
      sortedClubs: sorted,
      preferredApproachYards: preferredApproachYards,
      aggressiveTeeClub: aggressiveTeeClub,
    );

    final options = <CaddiePlanOption>[aggressiveOption];
    if (smartTeeClub != null) {
      final smartCarry = smartTeeClub.targetYardage!;
      final smartRemaining = math.max(0, effectiveYards - smartCarry);
      final smartApproach = _formatApproachStep(
        remainingYards: smartRemaining,
        sortedClubs: sorted,
      );
      final smartSteps = <CaddieShotStep>[
        CaddieShotStep(
          clubLabel: smartTeeClub.name,
          club: smartTeeClub,
          yards: smartCarry,
        ),
        smartApproach,
      ];
      options.add(
        CaddiePlanOption(
          type: CaddiePlanOptionType.smartLayup,
          title: 'Smart Layup',
          summary: '${smartSteps[0].formatted} → ${smartSteps[1].formatted}',
          steps: smartSteps,
          layupCarryYards: smartCarry,
          remainingApproachYards: smartRemaining,
        ),
      );
    }

    return CaddieHolePlan(
      effectiveYards: effectiveYards,
      actualYards: actualYards,
      usesPlaysLike: usesPlaysLike,
      preferredApproachYards: preferredApproachYards,
      hasYardagedClubs: true,
      options: List<CaddiePlanOption>.unmodifiable(options),
    );
  }

  static UserClub _pickAggressiveTeeClub({
    required int holeYards,
    required List<UserClub> sortedClubs,
  }) {
    // Prefer the longest club that still leaves a playable approach (at least 15y).
    for (final club in sortedClubs) {
      if (holeYards - club.targetYardage! >= 15) {
        return club;
      }
    }
    return sortedClubs.first;
  }

  static UserClub? _pickSmartLayupTeeClub({
    required int holeYards,
    required List<UserClub> sortedClubs,
    required int preferredApproachYards,
    required UserClub aggressiveTeeClub,
  }) {
    if (sortedClubs.length <= 1) return null;

    // Candidate tee clubs that leave a real approach shot (>= 25 yards).
    final candidates = sortedClubs
        .where((club) => holeYards - club.targetYardage! >= 25)
        .toList();
    if (candidates.isEmpty) return null;

    // Prefer clubs leaving >= minSmartApproachYards when any exist.
    final fullApproachCandidates = candidates
        .where(
          (club) => holeYards - club.targetYardage! >= minSmartApproachYards,
        )
        .toList();
    final pool = fullApproachCandidates.isNotEmpty
        ? fullApproachCandidates
        : candidates;

    UserClub? best;
    double bestScore = double.infinity;

    for (final club in pool) {
      final remaining = holeYards - club.targetYardage!;
      var score = (remaining - preferredApproachYards).abs().toDouble();

      // Slight bonus for picking a distinct club from Aggressive when scores
      // are practically tied, giving the golfer a genuine layup alternative.
      if (club.name == aggressiveTeeClub.name && pool.length > 1) {
        score += 3.0;
      }

      if (score < bestScore) {
        bestScore = score;
        best = club;
      }
    }

    // If the best smart layup is identical to Aggressive (e.g. a 520y Par 5
    // where even Driver leaves 260y), still return the next-best club only if
    // it actually gets closer to preferredApproachYards; otherwise avoid a
    // redundant duplicate option.
    if (best != null && best.name == aggressiveTeeClub.name) {
      return null;
    }

    return best;
  }

  static CaddieShotStep _formatApproachStep({
    required int remainingYards,
    required List<UserClub> sortedClubs,
  }) {
    if (remainingYards <= 0) {
      return const CaddieShotStep(clubLabel: 'Chip', yards: 0);
    }
    final matched = matchClub(actualYards: remainingYards, clubs: sortedClubs);
    return CaddieShotStep(
      clubLabel: matched?.label ?? 'Approach',
      club: matched?.club,
      yards: remainingYards,
    );
  }
}
