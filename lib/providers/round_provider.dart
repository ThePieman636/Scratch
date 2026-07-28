//Round Provider. Gets the hole information

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/round.dart';
import '../data/sample_round.dart';

/*  A StateNotifier holds one piece of state (a Round) and exposes
    methods that are the ONLY way to change it - The UI never edits states
    directly, it jst calls these methods.  */

class RoundNotifier extends StateNotifier<Round> {
  RoundNotifier() : super(buildSampleRound()); // Starting State

  void changeScore(int holeIndex, int delta) {
    final updatedHoles = [...state.holes]; //Copies the list
    updatedHoles[holeIndex] = updatedHoles[holeIndex].copyWith(
      score: updatedHoles[holeIndex].score + delta,
    ); //Triggers UI rebuild
    state = state.copyWith(holes: updatedHoles); 
  }
}

//This is what widgets will actually read from
final roundProvider = StateNotifierProvider<RoundNotifier, Round>((ref) {
  return RoundNotifier();
});
