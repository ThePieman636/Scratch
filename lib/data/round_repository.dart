import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/hole.dart';
import '../models/round.dart';

abstract class RoundRepository {
  Future<List<Round>> fetchRounds();
  Future<Round> saveRound(Round round);
  Future<void> deleteRound(String id);
}

/// Maps a Supabase `rounds` row (with embedded `hole_scores`) to a [Round].
Round roundFromSupabaseRow(Map<String, dynamic> row) {
  final rawHoles =
      (row['hole_scores'] as List<dynamic>? ?? const <dynamic>[])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList()
        ..sort(
          (a, b) =>
              (a['hole_number'] as int).compareTo(b['hole_number'] as int),
        );

  final holes = rawHoles
      .map(
        (h) => Hole(
          number: h['hole_number'] as int,
          par: h['par'] as int,
          score: (h['score'] as int?) ?? 0,
          putts: (h['putts'] as int?) ?? 0,
          fairwayHit: h['fairway_hit'] as bool?,
          greenInRegulation: (h['green_in_regulation'] as bool?) ?? false,
        ),
      )
      .toList();

  return Round(
    id: row['id'] as String?,
    courseName: row['course_name'] as String,
    datePlayed: DateTime.parse(row['date_played'] as String),
    length: RoundLength.values.byName(row['length'] as String),
    holes: holes,
  );
}

/// Converts a [Round] to a payload suitable for inserting into `public.rounds`.
Map<String, dynamic> roundToSupabaseInsert(
  Round round, {
  required String userId,
}) {
  return {
    if (round.id != null) 'id': round.id,
    'user_id': userId,
    'course_name': round.courseName,
    'length': round.length.name,
    'date_played': round.datePlayed.toUtc().toIso8601String(),
  };
}

/// Converts a [Hole] to a payload suitable for inserting into `public.hole_scores`.
Map<String, dynamic> holeToSupabaseInsert(
  Hole hole, {
  required String roundId,
  required String userId,
}) {
  return {
    'round_id': roundId,
    'user_id': userId,
    'hole_number': hole.number,
    'par': hole.par,
    'score': hole.score,
    'putts': hole.putts,
    'fairway_hit': hole.fairwayHit,
    'green_in_regulation': hole.greenInRegulation,
  };
}

class SupabaseRoundRepository implements RoundRepository {
  final SupabaseClient? _injectedClient;

  SupabaseRoundRepository({SupabaseClient? client}) : _injectedClient = client;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  @override
  Future<List<Round>> fetchRounds() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const [];

    final rows = await _client
        .from('rounds')
        .select('id, course_name, length, date_played, hole_scores(*)')
        .eq('user_id', userId)
        .order('date_played', ascending: false);

    return (rows as List<dynamic>)
        .map(
          (row) => roundFromSupabaseRow(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  @override
  Future<Round> saveRound(Round round) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Cannot save round without an authenticated user.');
    }

    final insertedRound = await _client
        .from('rounds')
        .insert(roundToSupabaseInsert(round, userId: userId))
        .select('id')
        .single();

    final roundId = insertedRound['id'] as String;

    if (round.holes.isNotEmpty) {
      try {
        await _client
            .from('hole_scores')
            .insert(
              round.holes
                  .map(
                    (hole) => holeToSupabaseInsert(
                      hole,
                      roundId: roundId,
                      userId: userId,
                    ),
                  )
                  .toList(),
            );
      } catch (_) {
        // Avoid leaving an orphaned round without hole scores if batch insert fails.
        await _client.from('rounds').delete().eq('id', roundId);
        rethrow;
      }
    }

    return round.copyWith(id: roundId);
  }

  @override
  Future<void> deleteRound(String id) async {
    await _client.from('rounds').delete().eq('id', id);
  }
}

/// In-memory repository implementation useful for tests and offline previews.
class InMemoryRoundRepository implements RoundRepository {
  final List<Round> _rounds;
  int _idCounter = 0;

  InMemoryRoundRepository({List<Round>? initialRounds})
    : _rounds = List<Round>.from(initialRounds ?? const <Round>[]);

  String _generateId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';

  @override
  Future<List<Round>> fetchRounds() async {
    final sorted = [..._rounds]
      ..sort((a, b) => b.datePlayed.compareTo(a.datePlayed));
    return List.unmodifiable(sorted);
  }

  @override
  Future<Round> saveRound(Round round) async {
    final saved = round.id == null ? round.copyWith(id: _generateId()) : round;
    _rounds.removeWhere((existing) => existing.id == saved.id);
    _rounds.add(saved);
    return saved;
  }

  @override
  Future<void> deleteRound(String id) async {
    _rounds.removeWhere((round) => round.id == id);
  }
}

final roundRepositoryProvider = Provider<RoundRepository>((ref) {
  return SupabaseRoundRepository();
});
