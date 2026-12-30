import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hole_pin_repository.dart';
import '../models/course_hole_pin.dart';
import '../models/hole.dart';
import '../services/osm_hole_import_service.dart';
import 'round_provider.dart';

/// Builds scorecard expectations from a round's holes when the round carries
/// real scorecard data (yardages or varied pars). Returns `null` for blank
/// custom courses whose holes are all default Par 4 with no yardage so real
/// Par 3 / Par 5 holes are never penalized.
Map<int, HoleScorecardExpectation>? buildHoleScorecardExpectations(
  List<Hole> holes,
) {
  if (holes.isEmpty) return null;
  final hasScorecardData = holes.any(
    (hole) => hole.yardage != null || hole.par != 4,
  );
  if (!hasScorecardData) return null;

  return Map<int, HoleScorecardExpectation>.unmodifiable({
    for (final hole in holes) hole.number: (par: hole.par, yards: hole.yardage),
  });
}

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

class CourseOsmImportStatusNotifier extends Notifier<OsmHoleImportStatus?> {
  CourseOsmImportStatusNotifier(this.courseKey);

  final String courseKey;

  @override
  OsmHoleImportStatus? build() => null;

  void setStatus(OsmHoleImportStatus? status) {
    state = status;
  }
}

/// Reports the latest OSM hole import status (`success`, `unmapped`, or
/// `networkFailure`) per course so the HUD can offer a compact Retry chip on
/// network errors while staying quiet on genuinely unmapped courses.
final courseOsmImportStatusProvider =
    NotifierProvider.family<
      CourseOsmImportStatusNotifier,
      OsmHoleImportStatus?,
      String
    >(CourseOsmImportStatusNotifier.new);

class CourseHolePinsNotifier extends AsyncNotifier<Map<int, CourseHolePin>> {
  CourseHolePinsNotifier(this.courseKey);

  final String courseKey;
  final Set<String> _attemptedOsmImports = <String>{};

  void _publishImportStatus(OsmHoleImportStatus? status) {
    Future.microtask(() {
      if (!ref.mounted) return;
      ref
          .read(courseOsmImportStatusProvider(courseKey).notifier)
          .setStatus(status);
    });
  }

  @override
  Future<Map<int, CourseHolePin>> build() async {
    _attemptedOsmImports.clear();
    final savedPins = await ref
        .read(holePinRepositoryProvider)
        .fetchPinsForCourse(courseKey);

    final activeRound = ref.read(roundProvider);
    final lat = activeRound.courseLatitude;
    final lng = activeRound.courseLongitude;
    final activeCourseName = activeRound.courseName.trim();
    final hasCoords = lat != null && lng != null;

    if (activeRound.courseKey == courseKey &&
        (hasCoords || activeCourseName.isNotEmpty)) {
      final totalHoles = activeRound.holes.length;
      if (_hasMissingPins(savedPins, expectedHoles: totalHoles)) {
        final expectations = buildHoleScorecardExpectations(activeRound.holes);
        final attemptKey = _attemptKey(
          latitude: lat,
          longitude: lng,
          courseName: activeCourseName,
        );
        _attemptedOsmImports.add(attemptKey);
        final result = await ref
            .read(osmHoleImportServiceProvider)
            .fetchHolesNearCourseWithStatus(
              latitude: lat,
              longitude: lng,
              courseName: activeCourseName.isNotEmpty ? activeCourseName : null,
              holeExpectations: expectations,
            );
        _publishImportStatus(result.status);
        if (result.hasHoles) {
          return mergeHolePinsWithOsm(
            courseKey: courseKey,
            savedPins: savedPins,
            importedHoles: result.holes,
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

  /// Queries [OsmHoleImportService] when any hole in `1..expectedHoles` is
  /// missing a tee or green pin, merging imported pins non-destructively onto
  /// existing saved pins. Supports geocoding by [courseName] when coordinates
  /// are omitted, and [forceRetry] to re-attempt after transient failures.
  Future<OsmHoleImportStatus?> importOsmPinsIfNeeded({
    double? latitude,
    double? longitude,
    String? courseName,
    Map<int, HoleScorecardExpectation>? holeExpectations,
    int expectedHoles = 18,
    bool forceRetry = false,
  }) async {
    final trimmedName = courseName?.trim();
    final hasCoords = latitude != null && longitude != null;
    if (!hasCoords && (trimmedName == null || trimmedName.isEmpty)) {
      return null;
    }

    final attemptKey = _attemptKey(
      latitude: latitude,
      longitude: longitude,
      courseName: trimmedName,
    );
    if (!forceRetry && _attemptedOsmImports.contains(attemptKey)) {
      return ref.read(courseOsmImportStatusProvider(courseKey));
    }

    Map<int, CourseHolePin> current;
    try {
      current = await future;
    } catch (_) {
      return null;
    }
    if (!ref.mounted) return null;
    if (!forceRetry && _attemptedOsmImports.contains(attemptKey)) {
      return ref.read(courseOsmImportStatusProvider(courseKey));
    }
    if (!_hasMissingPins(current, expectedHoles: expectedHoles)) {
      _attemptedOsmImports.add(attemptKey);
      return OsmHoleImportStatus.success;
    }

    _attemptedOsmImports.add(attemptKey);
    final result = await ref
        .read(osmHoleImportServiceProvider)
        .fetchHolesNearCourseWithStatus(
          latitude: latitude,
          longitude: longitude,
          courseName: trimmedName,
          holeExpectations: holeExpectations,
        );
    if (!ref.mounted) return null;

    ref
        .read(courseOsmImportStatusProvider(courseKey).notifier)
        .setStatus(result.status);

    if (result.hasHoles) {
      // Re-read the latest state so any manual pin placed while OSM was loading
      // is never overwritten.
      final latest = state.value ?? current;
      final merged = mergeHolePinsWithOsm(
        courseKey: courseKey,
        savedPins: latest,
        importedHoles: result.holes,
      );
      state = AsyncData(merged);
    }

    return result.status;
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

  String _attemptKey({
    double? latitude,
    double? longitude,
    String? courseName,
  }) {
    if (latitude != null && longitude != null) {
      return '${latitude.toStringAsFixed(3)},${longitude.toStringAsFixed(3)}';
    }
    return 'name:${courseName?.toLowerCase() ?? ''}';
  }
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
