import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/round.dart';

class RoundHistoryNotifier extends Notifier<List<Round>> {
  int _idCounter = 0;

  @override
  List<Round> build() => const [];

  String _generateId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';

  void addRound(Round round) {
    final roundWithId = round.id == null
        ? round.copyWith(id: _generateId())
        : round;
    final updated = [...state, roundWithId]
      ..sort((a, b) => b.datePlayed.compareTo(a.datePlayed));
    state = List.unmodifiable(updated);
  }

  void deleteRound(String id) {
    state = List.unmodifiable(state.where((round) => round.id != id));
  }
}

final roundHistoryProvider =
    NotifierProvider<RoundHistoryNotifier, List<Round>>(
      RoundHistoryNotifier.new,
    );
