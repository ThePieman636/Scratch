//Round Provider. Gets the hole information

import 'package:flutter_riverpod/legacy.dart';
import '../models/round.dart';
import '../data/sample_round.dart';

/*  A StateNotifier holds one piece of state (a Round) and exposes
    methods that are the ONLY way to change it - The UI never edits states
    directly, it just calls these methods.  */

class RoundNotifier extends StateNotifier<Round> {
  RoundNotifier() : super(buildSampleRound()); // Starting State

  void changeScore(int holeIndex, int delta) {
    final updatedHoles = [...state.holes]; //Copies the list
    updatedHoles[holeIndex] = updatedHoles[holeIndex].copyWith(
      score: updatedHoles[holeIndex].score + delta,
    ); //Triggers UI rebuild
    state = state.copyWith(holes: updatedHoles);
  }

  void toggleFairwayHit(int holeIndex) {
    // Same 3 steps as ChangeScore
    final updatedHoles = [...state.holes]; //copies the list of holes
    updatedHoles[holeIndex] = updatedHoles[holeIndex].copyWith(
      fairwayHit: !updatedHoles[holeIndex].fairwayHit,
    );
    state = state.copyWith(holes: updatedHoles);
  }

  void toggleGreenInRegulation(int holeIndex) {
    final updatedHoles = [...state.holes];
    updatedHoles[holeIndex] = updatedHoles[holeIndex].copyWith(
      greenInRegulation: !updatedHoles[holeIndex].greenInRegulation,
    );
    state = state.copyWith(holes: updatedHoles);
  }
}

//This is what widgets will actually read from
final roundProvider = StateNotifierProvider<RoundNotifier, Round>((ref) {
  return RoundNotifier();
});
