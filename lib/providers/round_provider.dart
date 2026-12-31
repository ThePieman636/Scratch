// Round Provider. Gets the hole information

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/sample_round.dart';
import '../models/hole.dart';
import '../models/round.dart';
import '../models/shot.dart';

/*  A Notifier holds one piece of state (a Round) and exposes
    methods that are the ONLY way to change it - The UI never edits state
    directly, it just calls these methods.  */

class RoundNotifier extends Notifier<Round> {
  @override
  Round build() => buildSampleRound(); // Starting state

  void changeScore(int holeIndex, int delta) {
    final updatedHoles = [...state.holes]; // Copies the list
    final hole = updatedHoles[holeIndex];
    updatedHoles[holeIndex] = hole.copyWith(
      score: (hole.score + delta).clamp(0, 20),
    ); // Triggers UI rebuild
    state = state.copyWith(holes: updatedHoles);
  }

  /// Smart inline stroke stepper:
  /// - From unscored (`0`): `+` jumps directly to the hole's par (1 tap for Par),
  ///   and `−` jumps directly to `max(1, par - 1)` (1 tap for Birdie).
  /// - Once scored (`> 0`): steps by ±1, clamped to `0..20` (allowing decrementing
  ///   back to `0` to clear the hole score).
  void stepHoleScore(int holeIndex, {required bool increment}) {
    final updatedHoles = [...state.holes];
    final hole = updatedHoles[holeIndex];
    final int nextScore;
    if (hole.score == 0) {
      nextScore = (increment ? hole.par : max(1, hole.par - 1)).clamp(1, 20);
    } else {
      nextScore = (hole.score + (increment ? 1 : -1)).clamp(0, 20);
    }
    updatedHoles[holeIndex] = hole.copyWith(score: nextScore);
    state = state.copyWith(holes: updatedHoles);
  }

  void changePutts(int holeIndex, int delta) {
    final updatedHoles = [...state.holes];
    final hole = updatedHoles[holeIndex];
    updatedHoles[holeIndex] = hole.copyWith(putts: max(0, hole.putts + delta));
    state = state.copyWith(holes: updatedHoles);
  }

  void toggleFairwayHit(int holeIndex) {
    final hole = state.holes[holeIndex];
    if (hole.par == 3) return;
    // Same 3 steps as changeScore
    final updatedHoles = [...state.holes]; // Copies the list of holes
    updatedHoles[holeIndex] = hole.copyWith(
      fairwayHit: !(hole.fairwayHit ?? false),
    );
    state = state.copyWith(holes: updatedHoles);
  }

  void toggleGreenInRegulation(int holeIndex) {
    final updatedHoles = [...state.holes];
    final hole = updatedHoles[holeIndex];
    updatedHoles[holeIndex] = hole.copyWith(
      greenInRegulation: !hole.greenInRegulation,
    );
    state = state.copyWith(holes: updatedHoles);
  }

  void addShot({
    required int holeNumber,
    required String club,
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
    required int distanceYards,
  }) {
    final existingForHole = state.shotsForHole(holeNumber);
    final nextShotNumber = existingForHole.length + 1;
    final newShot = Shot(
      roundId: state.id,
      holeNumber: holeNumber,
      shotNumber: nextShotNumber,
      club: club,
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
      distanceYards: max(0, distanceYards),
    );
    state = state.copyWith(
      shots: List<Shot>.unmodifiable([...state.shots, newShot]),
    );
  }

  void deleteShot({required int holeNumber, required int shotNumber}) {
    final otherHoleShots = state.shots
        .where((shot) => shot.holeNumber != holeNumber)
        .toList();
    final remainingHoleShots = state.shots
        .where(
          (shot) =>
              shot.holeNumber == holeNumber && shot.shotNumber != shotNumber,
        )
        .toList();

    final renumbered = List<Shot>.generate(
      remainingHoleShots.length,
      (index) => remainingHoleShots[index].copyWith(shotNumber: index + 1),
    );

    final updated = [...otherHoleShots, ...renumbered]
      ..sort((a, b) {
        final holeCompare = a.holeNumber.compareTo(b.holeNumber);
        return holeCompare != 0
            ? holeCompare
            : a.shotNumber.compareTo(b.shotNumber);
      });

    state = state.copyWith(shots: List<Shot>.unmodifiable(updated));
  }

  void startNewRound({
    String? courseId,
    required String courseName,
    double? courseLatitude,
    double? courseLongitude,
    required RoundLength length,
    List<Hole>? holes,
  }) {
    ref.read(pendingShotProvider.notifier).clear();
    state = Round(
      courseId: courseId,
      courseName: courseName,
      courseLatitude: courseLatitude,
      courseLongitude: courseLongitude,
      datePlayed: DateTime.now(),
      length: length,
      holes: (holes != null && holes.isNotEmpty)
          ? List<Hole>.unmodifiable(holes)
          : buildDefaultHoles(length),
      shots: const [],
    );
  }
}

class PendingShotNotifier extends Notifier<PendingShot?> {
  @override
  PendingShot? build() => null;

  void start(PendingShot shot) {
    state = shot;
  }

  void clear() {
    state = null;
  }
}

// This is what widgets will actually read from
final roundProvider = NotifierProvider<RoundNotifier, Round>(RoundNotifier.new);

final pendingShotProvider = NotifierProvider<PendingShotNotifier, PendingShot?>(
  PendingShotNotifier.new,
);
