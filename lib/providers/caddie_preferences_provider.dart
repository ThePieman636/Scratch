import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/caddie_planner.dart';

/// Persisted user preferences for Plays Like adjustments and Pocket Caddie.
class CaddiePreferences {
  /// Preferred approach distance (yards) targeted by Smart Layup plans.
  final int preferredApproachYards;

  /// Whether Plays Like (slope/wind/temp) adjustments are active on the HUD.
  final bool playsLikeEnabled;

  const CaddiePreferences({
    this.preferredApproachYards = defaultPreferredApproachYards,
    this.playsLikeEnabled = true,
  });

  CaddiePreferences copyWith({
    int? preferredApproachYards,
    bool? playsLikeEnabled,
  }) {
    return CaddiePreferences(
      preferredApproachYards:
          preferredApproachYards ?? this.preferredApproachYards,
      playsLikeEnabled: playsLikeEnabled ?? this.playsLikeEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CaddiePreferences &&
        other.preferredApproachYards == preferredApproachYards &&
        other.playsLikeEnabled == playsLikeEnabled;
  }

  @override
  int get hashCode => Object.hash(preferredApproachYards, playsLikeEnabled);
}

abstract class CaddiePreferencesRepository {
  Future<CaddiePreferences> load();
  Future<void> save(CaddiePreferences preferences);
}

/// Local storage repository backed by [SharedPreferences].
class SharedPreferencesCaddiePreferencesRepository
    implements CaddiePreferencesRepository {
  static const String preferredApproachKey = 'caddie_preferred_approach_yards';
  static const String playsLikeEnabledKey = 'caddie_plays_like_enabled';

  @override
  Future<CaddiePreferences> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final approach =
          prefs.getInt(preferredApproachKey) ?? defaultPreferredApproachYards;
      final playsLike = prefs.getBool(playsLikeEnabledKey) ?? true;
      return CaddiePreferences(
        preferredApproachYards: approach.clamp(50, 160),
        playsLikeEnabled: playsLike,
      );
    } catch (_) {
      return const CaddiePreferences();
    }
  }

  @override
  Future<void> save(CaddiePreferences preferences) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        preferredApproachKey,
        preferences.preferredApproachYards,
      );
      await prefs.setBool(playsLikeEnabledKey, preferences.playsLikeEnabled);
    } catch (_) {
      // Ignore local storage errors so gameplay is never interrupted.
    }
  }
}

/// In-memory repository for fast, platform-channel-free unit & widget tests.
class InMemoryCaddiePreferencesRepository
    implements CaddiePreferencesRepository {
  CaddiePreferences _stored;

  InMemoryCaddiePreferencesRepository({
    CaddiePreferences initial = const CaddiePreferences(),
  }) : _stored = initial;

  CaddiePreferences get stored => _stored;

  @override
  Future<CaddiePreferences> load() async => _stored;

  @override
  Future<void> save(CaddiePreferences preferences) async {
    _stored = preferences;
  }
}

final caddiePreferencesRepositoryProvider =
    Provider<CaddiePreferencesRepository>((ref) {
      return SharedPreferencesCaddiePreferencesRepository();
    });

class CaddiePreferencesNotifier extends Notifier<CaddiePreferences> {
  bool _hasLocalMutation = false;

  @override
  CaddiePreferences build() {
    _hasLocalMutation = false;
    unawaited(_hydrate());
    return const CaddiePreferences();
  }

  Future<void> _hydrate() async {
    final loaded = await ref.read(caddiePreferencesRepositoryProvider).load();
    if (!_hasLocalMutation && ref.mounted) {
      state = loaded;
    }
  }

  Future<void> setPreferredApproachYards(int yards) async {
    final clamped = yards.clamp(50, 160);
    _hasLocalMutation = true;
    final next = state.copyWith(preferredApproachYards: clamped);
    state = next;
    await ref.read(caddiePreferencesRepositoryProvider).save(next);
  }

  Future<void> setPlaysLikeEnabled(bool enabled) async {
    _hasLocalMutation = true;
    final next = state.copyWith(playsLikeEnabled: enabled);
    state = next;
    await ref.read(caddiePreferencesRepositoryProvider).save(next);
  }
}

final caddiePreferencesProvider =
    NotifierProvider<CaddiePreferencesNotifier, CaddiePreferences>(
      CaddiePreferencesNotifier.new,
    );
