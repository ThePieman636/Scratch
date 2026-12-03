// Round Provider. Gets the hole information

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/sample_round.dart';
import '../models/hole.dart';
import '../models/round.dart';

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
      score: max(0, hole.score + delta),
    ); // Triggers UI rebuild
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

  void startNewRound({
    required String courseName,
    required RoundLength length,
    List<Hole>? holes,
  }) {
    state = Round(
      courseName: courseName,
      datePlayed: DateTime.now(),
      length: length,
      holes: (holes != null && holes.isNotEmpty)
          ? List<Hole>.unmodifiable(holes)
          : buildDefaultHoles(length),
    );
  }
}

// This is what widgets will actually read from
final roundProvider = NotifierProvider<RoundNotifier, Round>(RoundNotifier.new);
