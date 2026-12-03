import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/round_repository.dart';
import '../models/round.dart';

class RoundHistoryNotifier extends AsyncNotifier<List<Round>> {
  @override
  Future<List<Round>> build() async {
    return ref.read(roundRepositoryProvider).fetchRounds();
  }

  Future<void> addRound(Round round) async {
    final savedRound = await ref.read(roundRepositoryProvider).saveRound(round);
    final current = state.value ?? const <Round>[];
    final updated = [
      ...current.where((existing) => existing.id != savedRound.id),
      savedRound,
    ]..sort((a, b) => b.datePlayed.compareTo(a.datePlayed));
    state = AsyncData(List.unmodifiable(updated));
  }

  Future<void> deleteRound(String id) async {
    await ref.read(roundRepositoryProvider).deleteRound(id);
    final current = state.value ?? const <Round>[];
    state = AsyncData(
      List.unmodifiable(current.where((round) => round.id != id)),
    );
  }
}

final roundHistoryProvider =
    AsyncNotifierProvider<RoundHistoryNotifier, List<Round>>(
      RoundHistoryNotifier.new,
    );
