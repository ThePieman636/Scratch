import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hole_pin_repository.dart';
import '../models/course_hole_pin.dart';
import '../services/osm_hole_import_service.dart';
import 'round_provider.dart';

/// Non-destructively merges OSM auto-imported holes onto existing saved pins:
/// - Saved tee/green coordinates are NEVER overwritten.
/// - Missing tee or green coordinates are filled from [importedHoles] and
///   flagged as auto-imported so the HUD can show a subtle indicator.
Map<int, CourseHolePin> mergeHolePinsWithOsm({
  required String courseKey,
  required Map<int, CourseHolePin> savedPins,
  required Map<int, ImportedOsmHole> importedHoles,
}) {
  if (importedHoles.isEmpty) {
    return Map<int, CourseHolePin>.unmodifiable(savedPins);
  }

  final merged = Map<int, CourseHolePin>.from(savedPins);

  for (final entry in importedHoles.entries) {
    final holeNumber = entry.key;
    final imported = entry.value;
    final existing = merged[holeNumber];

    if (existing == null) {
      merged[holeNumber] = CourseHolePin(
        courseKey: courseKey,
        holeNumber: holeNumber,
        teeLat: imported.teePosition.latitude,
        teeLng: imported.teePosition.longitude,
        greenLat: imported.greenPosition.latitude,
        greenLng: imported.greenPosition.longitude,
        isTeeAutoImported: true,
        isGreenAutoImported: true,
        greenFrontPosition: imported.greenFrontPosition,
        greenBackPosition: imported.greenBackPosition,
      );
      continue;
    }

    if (existing.hasTee && existing.hasGreen) {
      // User already saved both tee and green pins — never overwrite.
      continue;
    }

    merged[holeNumber] = existing.copyWith(
      teeLat: existing.hasTee ? existing.teeLat : imported.teePosition.latitude,
      teeLng: existing.hasTee
          ? existing.teeLng
          : imported.teePosition.longitude,
      greenLat: existing.hasGreen
          ? existing.greenLat
          : imported.greenPosition.latitude,
      greenLng: existing.hasGreen
          ? existing.greenLng
          : imported.greenPosition.longitude,
      isTeeAutoImported: existing.hasTee ? existing.isTeeAutoImported : true,
      isGreenAutoImported: existing.hasGreen
          ? existing.isGreenAutoImported
          : true,
      greenFrontPosition: existing.hasGreen
          ? existing.greenFrontPosition
          : imported.greenFrontPosition,
      greenBackPosition: existing.hasGreen
          ? existing.greenBackPosition
          : imported.greenBackPosition,
    );
  }

  return Map<int, CourseHolePin>.unmodifiable(merged);
}

class CourseHolePinsNotifier extends AsyncNotifier<Map<int, CourseHolePin>> {
  CourseHolePinsNotifier(this.courseKey);

  final String courseKey;
  final Set<String> _attemptedOsmImports = <String>{};

  @override
  Future<Map<int, CourseHolePin>> build() async {
    _attemptedOsmImports.clear();
    final savedPins = await ref
        .read(holePinRepositoryProvider)
        .fetchPinsForCourse(courseKey);

    final activeRound = ref.read(roundProvider);
    final lat = activeRound.courseLatitude;
    final lng = activeRound.courseLongitude;
    if (activeRound.courseKey == courseKey && lat != null && lng != null) {
      final totalHoles = activeRound.holes.length;
      if (_hasMissingPins(savedPins, expectedHoles: totalHoles)) {
        final coordKey = _coordKey(lat, lng);
        _attemptedOsmImports.add(coordKey);
        final imported = await ref
            .read(osmHoleImportServiceProvider)
            .fetchHolesNearCourse(latitude: lat, longitude: lng);
        if (imported.isNotEmpty) {
          return mergeHolePinsWithOsm(
            courseKey: courseKey,
            savedPins: savedPins,
            importedHoles: imported,
          );
        }
      }
    }

    return savedPins;
  }

  Future<void> refresh() async {
    _attemptedOsmImports.clear();
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => build());
  }

  /// Queries [OsmHoleImportService] for ([latitude], [longitude]) when any
  /// hole in `1..expectedHoles` is missing a tee or green pin, merging imported
  /// pins non-destructively onto existing saved pins.
  Future<void> importOsmPinsIfNeeded({
    required double latitude,
    required double longitude,
    int expectedHoles = 18,
  }) async {
    final coordKey = _coordKey(latitude, longitude);
    if (_attemptedOsmImports.contains(coordKey)) return;

    Map<int, CourseHolePin> current;
    try {
      current = await future;
    } catch (_) {
      return;
    }
    if (!ref.mounted) return;
    if (_attemptedOsmImports.contains(coordKey)) return;
    if (!_hasMissingPins(current, expectedHoles: expectedHoles)) {
      _attemptedOsmImports.add(coordKey);
      return;
    }

    _attemptedOsmImports.add(coordKey);
    final imported = await ref
        .read(osmHoleImportServiceProvider)
        .fetchHolesNearCourse(latitude: latitude, longitude: longitude);
    if (!ref.mounted || imported.isEmpty) return;

    // Re-read the latest state so any manual pin placed while OSM was loading
    // is never overwritten.
    final latest = state.value ?? current;
    final merged = mergeHolePinsWithOsm(
      courseKey: courseKey,
      savedPins: latest,
      importedHoles: imported,
    );
    state = AsyncData(merged);
  }

  Future<CourseHolePin> setTeePin({
    required int holeNumber,
    required double lat,
    required double lng,
  }) async {
    final current = state.value ?? const <int, CourseHolePin>{};
    final existing = current[holeNumber];
    final nextPin =
        existing?.copyWith(
          teeLat: lat,
          teeLng: lng,
          isTeeAutoImported: false,
        ) ??
        CourseHolePin(
          courseKey: courseKey,
          holeNumber: holeNumber,
          teeLat: lat,
          teeLng: lng,
        );

    final saved = await ref.read(holePinRepositoryProvider).upsertPin(nextPin);
    final resolved = saved.copyWith(
      isTeeAutoImported: false,
      isGreenAutoImported: false,
      greenFrontPosition: existing?.greenFrontPosition,
      greenBackPosition: existing?.greenBackPosition,
    );
    final updated = Map<int, CourseHolePin>.from(current)
      ..[holeNumber] = resolved;
    state = AsyncData(Map<int, CourseHolePin>.unmodifiable(updated));
    return resolved;
  }

  Future<CourseHolePin> setGreenPin({
    required int holeNumber,
    required double lat,
    required double lng,
  }) async {
    final current = state.value ?? const <int, CourseHolePin>{};
    final existing = current[holeNumber];
    final nextPin =
        existing?.copyWith(
          greenLat: lat,
          greenLng: lng,
          isGreenAutoImported: false,
          clearGreenBounds: true,
        ) ??
        CourseHolePin(
          courseKey: courseKey,
          holeNumber: holeNumber,
          greenLat: lat,
          greenLng: lng,
        );

    final saved = await ref.read(holePinRepositoryProvider).upsertPin(nextPin);
    final resolved = saved.copyWith(
      isTeeAutoImported: false,
      isGreenAutoImported: false,
      clearGreenBounds: true,
    );
    final updated = Map<int, CourseHolePin>.from(current)
      ..[holeNumber] = resolved;
    state = AsyncData(Map<int, CourseHolePin>.unmodifiable(updated));
    return resolved;
  }

  bool _hasMissingPins(
    Map<int, CourseHolePin> pins, {
    required int expectedHoles,
  }) {
    final limit = expectedHoles.clamp(1, 18);
    for (var hole = 1; hole <= limit; hole++) {
      final pin = pins[hole];
      if (pin == null || !pin.hasTee || !pin.hasGreen) {
        return true;
      }
    }
    return false;
  }

  String _coordKey(double lat, double lng) =>
      '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';
}

final courseHolePinsProvider =
    AsyncNotifierProvider.family<
      CourseHolePinsNotifier,
      Map<int, CourseHolePin>,
      String
    >(CourseHolePinsNotifier.new);

final holePinProvider =
    Provider.family<CourseHolePin?, ({String courseKey, int holeNumber})>((
      ref,
      args,
    ) {
      final pins = ref.watch(courseHolePinsProvider(args.courseKey)).value;
      return pins?[args.holeNumber];
    });

/// Lightweight status indicator reporting whether the active hole's pins came
/// from OSM auto-import, manual saved pins, or a mix of both.
final holePinSourceProvider =
    Provider.family<HolePinSource?, ({String courseKey, int holeNumber})>((
      ref,
      args,
    ) {
      final pin = ref.watch(holePinProvider(args));
      if (pin == null || (!pin.hasTee && !pin.hasGreen)) return null;
      return pin.pinSource;
    });
