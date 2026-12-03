import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/hole.dart';
import '../models/round.dart';
import '../models/shot.dart';

abstract class RoundRepository {
  Future<List<Round>> fetchRounds();
  Future<Round> saveRound(Round round);
  Future<void> deleteRound(String id);
}

/// Maps a Supabase `shots` row to a [Shot].
Shot shotFromSupabaseRow(Map<String, dynamic> row) {
  final createdAtRaw = row['created_at'] as String?;
  return Shot(
    id: row['id'] as String?,
    roundId: row['round_id'] as String?,
    holeNumber: (row['hole_number'] as num).toInt(),
    shotNumber: (row['shot_number'] as num).toInt(),
    club: row['club'] as String?,
    startLat: (row['start_lat'] as num?)?.toDouble(),
    startLng: (row['start_lng'] as num?)?.toDouble(),
    endLat: (row['end_lat'] as num?)?.toDouble(),
    endLng: (row['end_lng'] as num?)?.toDouble(),
    distanceYards: (row['distance_yards'] as num?)?.toInt(),
    createdAt: createdAtRaw != null
        ? DateTime.parse(createdAtRaw)
        : DateTime.now(),
  );
}

/// Maps a Supabase `rounds` row (with embedded `hole_scores` and `shots`) to a [Round].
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

  final rawShots =
      (row['shots'] as List<dynamic>? ?? const <dynamic>[])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList()
        ..sort((a, b) {
          final holeCompare = (a['hole_number'] as int).compareTo(
            b['hole_number'] as int,
          );
          if (holeCompare != 0) return holeCompare;
          return (a['shot_number'] as int).compareTo(b['shot_number'] as int);
        });

  final shots = rawShots.map(shotFromSupabaseRow).toList();

  return Round(
    id: row['id'] as String?,
    courseName: row['course_name'] as String,
    datePlayed: DateTime.parse(row['date_played'] as String),
    length: RoundLength.values.byName(row['length'] as String),
    holes: holes,
    shots: shots,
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

/// Converts a [Shot] to a payload suitable for inserting into `public.shots`.
Map<String, dynamic> shotToSupabaseInsert(
  Shot shot, {
  required String roundId,
  required String userId,
}) {
  return {
    if (shot.id != null) 'id': shot.id,
    'round_id': roundId,
    'user_id': userId,
    'hole_number': shot.holeNumber,
    'shot_number': shot.shotNumber,
    'club': shot.club,
    'start_lat': shot.startLat,
    'start_lng': shot.startLng,
    'end_lat': shot.endLat,
    'end_lng': shot.endLng,
    'distance_yards': shot.distanceYards,
    'created_at': shot.createdAt.toUtc().toIso8601String(),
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
        .select(
          'id, course_name, length, date_played, hole_scores(*), shots(*)',
        )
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

    try {
      if (round.holes.isNotEmpty) {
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
      }

      if (round.shots.isNotEmpty) {
        await _client
            .from('shots')
            .insert(
              round.shots
                  .map(
                    (shot) => shotToSupabaseInsert(
                      shot,
                      roundId: roundId,
                      userId: userId,
                    ),
                  )
                  .toList(),
            );
      }
    } catch (_) {
      // Avoid leaving an orphaned round without child rows if a batch insert fails.
      await _client.from('rounds').delete().eq('id', roundId);
      rethrow;
    }

    return round.copyWith(
      id: roundId,
      shots: round.shots
          .map((shot) => shot.copyWith(roundId: roundId))
          .toList(),
    );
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
