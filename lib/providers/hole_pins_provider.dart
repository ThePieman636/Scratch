import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hole_pin_repository.dart';
import '../models/course_hole_pin.dart';

class CourseHolePinsNotifier extends AsyncNotifier<Map<int, CourseHolePin>> {
  CourseHolePinsNotifier(this.courseKey);

  final String courseKey;

  @override
  Future<Map<int, CourseHolePin>> build() async {
    return ref.read(holePinRepositoryProvider).fetchPinsForCourse(courseKey);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(holePinRepositoryProvider).fetchPinsForCourse(courseKey),
    );
  }

  Future<CourseHolePin> setTeePin({
    required int holeNumber,
    required double lat,
    required double lng,
  }) async {
    final current = state.value ?? const <int, CourseHolePin>{};
    final existing = current[holeNumber];
    final nextPin =
        existing?.copyWith(teeLat: lat, teeLng: lng) ??
        CourseHolePin(
          courseKey: courseKey,
          holeNumber: holeNumber,
          teeLat: lat,
          teeLng: lng,
        );

    final saved = await ref.read(holePinRepositoryProvider).upsertPin(nextPin);
    final updated = Map<int, CourseHolePin>.from(current)..[holeNumber] = saved;
    state = AsyncData(Map<int, CourseHolePin>.unmodifiable(updated));
    return saved;
  }

  Future<CourseHolePin> setGreenPin({
    required int holeNumber,
    required double lat,
    required double lng,
  }) async {
    final current = state.value ?? const <int, CourseHolePin>{};
    final existing = current[holeNumber];
    final nextPin =
        existing?.copyWith(greenLat: lat, greenLng: lng) ??
        CourseHolePin(
          courseKey: courseKey,
          holeNumber: holeNumber,
          greenLat: lat,
          greenLng: lng,
        );

    final saved = await ref.read(holePinRepositoryProvider).upsertPin(nextPin);
    final updated = Map<int, CourseHolePin>.from(current)..[holeNumber] = saved;
    state = AsyncData(Map<int, CourseHolePin>.unmodifiable(updated));
    return saved;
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
