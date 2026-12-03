import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_club.dart';

abstract class UserClubRepository {
  Future<List<UserClub>> fetchClubs();
  Future<UserClub> addClub({
    required String name,
    required ClubCategory category,
    required int sortOrder,
    int? targetYardage,
  });
  Future<UserClub> updateTargetYardage({
    required String id,
    int? targetYardage,
  });
  Future<void> deleteClub(String id);
}

int compareUserClubs(UserClub a, UserClub b) {
  final orderCompare = a.sortOrder.compareTo(b.sortOrder);
  if (orderCompare != 0) return orderCompare;
  return a.createdAt.compareTo(b.createdAt);
}

class SupabaseUserClubRepository implements UserClubRepository {
  static const String _columns =
      'id, user_id, name, category, sort_order, target_yardage, created_at';

  final SupabaseClient? _injectedClient;

  SupabaseUserClubRepository({SupabaseClient? client})
    : _injectedClient = client;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  @override
  Future<List<UserClub>> fetchClubs() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const [];

    final rows = await _client
        .from('user_clubs')
        .select(_columns)
        .eq('user_id', userId)
        .order('sort_order', ascending: true)
        .order('created_at', ascending: true);

    return (rows as List<dynamic>)
        .map((row) => UserClub.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  @override
  Future<UserClub> addClub({
    required String name,
    required ClubCategory category,
    required int sortOrder,
    int? targetYardage,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Cannot add club without an authenticated user.');
    }

    final inserted = await _client
        .from('user_clubs')
        .insert({
          'user_id': userId,
          'name': name.trim(),
          'category': category.name,
          'sort_order': sortOrder,
          'target_yardage': targetYardage,
        })
        .select(_columns)
        .single();

    return UserClub.fromJson(Map<String, dynamic>.from(inserted));
  }

  @override
  Future<UserClub> updateTargetYardage({
    required String id,
    int? targetYardage,
  }) async {
    final updated = await _client
        .from('user_clubs')
        .update({'target_yardage': targetYardage})
        .eq('id', id)
        .select(_columns)
        .single();

    return UserClub.fromJson(Map<String, dynamic>.from(updated));
  }

  @override
  Future<void> deleteClub(String id) async {
    await _client.from('user_clubs').delete().eq('id', id);
  }
}

class InMemoryUserClubRepository implements UserClubRepository {
  final List<UserClub> _clubs;
  int _idCounter = 0;

  InMemoryUserClubRepository({List<UserClub>? initialClubs})
    : _clubs = List<UserClub>.from(initialClubs ?? const <UserClub>[]);

  String _generateId() =>
      'club-${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';

  @override
  Future<List<UserClub>> fetchClubs() async {
    final sorted = [..._clubs]..sort(compareUserClubs);
    return List<UserClub>.unmodifiable(sorted);
  }

  @override
  Future<UserClub> addClub({
    required String name,
    required ClubCategory category,
    required int sortOrder,
    int? targetYardage,
  }) async {
    final club = UserClub(
      id: _generateId(),
      name: name.trim(),
      category: category,
      sortOrder: sortOrder,
      targetYardage: targetYardage,
    );
    _clubs.add(club);
    return club;
  }

  @override
  Future<UserClub> updateTargetYardage({
    required String id,
    int? targetYardage,
  }) async {
    final index = _clubs.indexWhere((club) => club.id == id);
    if (index == -1) {
      throw StateError('Club $id not found.');
    }
    final updated = _clubs[index].copyWith(
      targetYardage: targetYardage,
      clearTargetYardage: targetYardage == null,
    );
    _clubs[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteClub(String id) async {
    _clubs.removeWhere((club) => club.id == id);
  }
}

final userClubRepositoryProvider = Provider<UserClubRepository>((ref) {
  return SupabaseUserClubRepository();
});
