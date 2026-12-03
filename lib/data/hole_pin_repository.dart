import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/course_hole_pin.dart';

abstract class HolePinRepository {
  Future<Map<int, CourseHolePin>> fetchPinsForCourse(String courseKey);
  Future<CourseHolePin> upsertPin(CourseHolePin pin);
}

class SupabaseHolePinRepository implements HolePinRepository {
  static const String _columns =
      'id, course_key, hole_number, tee_lat, tee_lng, green_lat, green_lng, updated_by, updated_at';

  final SupabaseClient? _injectedClient;

  SupabaseHolePinRepository({SupabaseClient? client})
    : _injectedClient = client;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  @override
  Future<Map<int, CourseHolePin>> fetchPinsForCourse(String courseKey) async {
    final normalizedKey = courseKey.trim().toLowerCase();
    if (normalizedKey.isEmpty) return const {};

    final rows = await _client
        .from('course_hole_pins')
        .select(_columns)
        .eq('course_key', normalizedKey)
        .order('hole_number', ascending: true);

    final result = <int, CourseHolePin>{};
    for (final row in (rows as List<dynamic>)) {
      final pin = CourseHolePin.fromJson(Map<String, dynamic>.from(row as Map));
      result[pin.holeNumber] = pin;
    }
    return Map<int, CourseHolePin>.unmodifiable(result);
  }

  @override
  Future<CourseHolePin> upsertPin(CourseHolePin pin) async {
    final userId = _client.auth.currentUser?.id;
    final payload = <String, dynamic>{
      'course_key': pin.courseKey.trim().toLowerCase(),
      'hole_number': pin.holeNumber,
      'tee_lat': pin.teeLat,
      'tee_lng': pin.teeLng,
      'green_lat': pin.greenLat,
      'green_lng': pin.greenLng,
      'updated_by': ?userId,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final saved = await _client
        .from('course_hole_pins')
        .upsert(payload, onConflict: 'course_key,hole_number')
        .select(_columns)
        .single();

    return CourseHolePin.fromJson(Map<String, dynamic>.from(saved));
  }
}

class InMemoryHolePinRepository implements HolePinRepository {
  final Map<String, Map<int, CourseHolePin>> _store = {};
  int _idCounter = 0;

  InMemoryHolePinRepository({List<CourseHolePin>? initialPins}) {
    if (initialPins != null) {
      for (final pin in initialPins) {
        final key = pin.courseKey.trim().toLowerCase();
        _store.putIfAbsent(key, () => {})[pin.holeNumber] = pin.copyWith(
          courseKey: key,
        );
      }
    }
  }

  String _generateId() =>
      'pin-${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';

  @override
  Future<Map<int, CourseHolePin>> fetchPinsForCourse(String courseKey) async {
    final key = courseKey.trim().toLowerCase();
    final coursePins = _store[key];
    if (coursePins == null) return const {};
    return Map<int, CourseHolePin>.unmodifiable(coursePins);
  }

  @override
  Future<CourseHolePin> upsertPin(CourseHolePin pin) async {
    final key = pin.courseKey.trim().toLowerCase();
    final coursePins = _store.putIfAbsent(key, () => {});
    final existing = coursePins[pin.holeNumber];
    final saved = pin.copyWith(
      id: existing?.id ?? pin.id ?? _generateId(),
      courseKey: key,
      updatedAt: DateTime.now().toUtc(),
    );
    coursePins[pin.holeNumber] = saved;
    return saved;
  }
}

final holePinRepositoryProvider = Provider<HolePinRepository>((ref) {
  return SupabaseHolePinRepository();
});
