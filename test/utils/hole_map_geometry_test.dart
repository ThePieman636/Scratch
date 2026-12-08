import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/utils/hole_map_geometry.dart';

void main() {
  group('calculateCompassBearing & calculateFairwayMapRotation', () {
    const origin = LatLng(36.5680, -121.9490);

    test('computes cardinal compass bearings accurately', () {
      expect(
        calculateCompassBearing(origin, const LatLng(36.5710, -121.9490)),
        closeTo(0.0, 0.5),
      );
      expect(
        calculateCompassBearing(origin, const LatLng(36.5680, -121.9450)),
        closeTo(90.0, 0.5),
      );
      expect(
        calculateCompassBearing(origin, const LatLng(36.5650, -121.9490)),
        closeTo(180.0, 0.5),
      );
      expect(
        calculateCompassBearing(origin, const LatLng(36.5680, -121.9530)),
        closeTo(270.0, 0.5),
      );
      expect(calculateCompassBearing(origin, origin), 0.0);
    });

    test('rotates map so tee-to-green fairway points straight up', () {
      // Northbound hole -> 0 deg map rotation
      expect(
        calculateFairwayMapRotation(origin, const LatLng(36.5710, -121.9490)),
        closeTo(0.0, 0.5),
      );
      // Eastbound hole (bearing 90°) -> -90° CCW rotation puts East at top
      expect(
        calculateFairwayMapRotation(origin, const LatLng(36.5680, -121.9450)),
        closeTo(-90.0, 0.5),
      );
      // Southbound hole (bearing 180°) -> 180° rotation puts South at top
      expect(
        calculateFairwayMapRotation(origin, const LatLng(36.5650, -121.9490)),
        closeTo(180.0, 0.5),
      );
      // Westbound hole (bearing 270°) -> +90° CW rotation puts West at top
      expect(
        calculateFairwayMapRotation(origin, const LatLng(36.5680, -121.9530)),
        closeTo(90.0, 0.5),
      );
    });

    test('shortestAngleDeltaDegrees takes the shortest arc across ±180°', () {
      expect(shortestAngleDeltaDegrees(170, -170), closeTo(20.0, 0.001));
      expect(shortestAngleDeltaDegrees(-170, 170), closeTo(-20.0, 0.001));
      expect(shortestAngleDeltaDegrees(0, -90), closeTo(-90.0, 0.001));
      expect(normalizeRotationDegrees(270), closeTo(-90.0, 0.001));
      expect(normalizeRotationDegrees(-180), closeTo(180.0, 0.001));
    });
  });

  group('buildHoleBounds', () {
    test('encloses both origin and green coordinates', () {
      const tee = LatLng(36.5680, -121.9500);
      const green = LatLng(36.5705, -121.9470);
      final bounds = buildHoleBounds(tee, green);

      expect(bounds.southWest.latitude, lessThanOrEqualTo(tee.latitude));
      expect(bounds.southWest.longitude, lessThanOrEqualTo(tee.longitude));
      expect(bounds.northEast.latitude, greaterThanOrEqualTo(green.latitude));
      expect(bounds.northEast.longitude, greaterThanOrEqualTo(green.longitude));
    });

    test('expands identical points to a non-degenerate bounding box', () {
      const point = LatLng(36.5680, -121.9490);
      final bounds = buildHoleBounds(point, point);

      expect(
        bounds.northEast.latitude - bounds.southWest.latitude,
        closeTo(defaultMinHoleBoundsSpanDegrees, 1e-6),
      );
      expect(
        bounds.northEast.longitude - bounds.southWest.longitude,
        closeTo(defaultMinHoleBoundsSpanDegrees, 1e-6),
      );
      expect(bounds.center.latitude, closeTo(point.latitude, 1e-6));
      expect(bounds.center.longitude, closeTo(point.longitude, 1e-6));
    });
  });

  group('resolveHoleCameraPlan', () {
    const fallback = LatLng(36.5685, -121.9490);

    test(
      'auto-framing prefers tee -> green, falling back to player -> green',
      () {
        final bothPins = CourseHolePin(
          courseKey: 'pebble beach',
          holeNumber: 1,
          teeLat: 36.5680,
          teeLng: -121.9500,
          greenLat: 36.5680,
          greenLng: -121.9470,
        );
        const playerSouth = LatLng(36.5660, -121.9470);

        final teePlan = resolveHoleCameraPlan(
          pin: bothPins,
          playerPosition: playerSouth,
          fallbackCenter: fallback,
        );
        expect(teePlan.hasBounds, isTrue);
        // Tee -> Green is due East (~90° bearing -> ~ -90° rotation)
        expect(teePlan.rotationDegrees, closeTo(-90.0, 0.5));

        // Without tee pin, falls back to player -> green (due North -> 0° rotation)
        final greenOnly = bothPins.copyWith(clearTee: true);
        final playerFallbackPlan = resolveHoleCameraPlan(
          pin: greenOnly,
          playerPosition: playerSouth,
          fallbackCenter: fallback,
        );
        expect(playerFallbackPlan.hasBounds, isTrue);
        expect(playerFallbackPlan.rotationDegrees, closeTo(0.0, 0.5));
      },
    );

    test('recenter prefers player -> green when on course, else tee -> green', () {
      final bothPins = CourseHolePin(
        courseKey: 'pebble beach',
        holeNumber: 1,
        teeLat: 36.5680,
        teeLng: -121.9500,
        greenLat: 36.5680,
        greenLng: -121.9470,
      );

      // Player ~220 yds south of green (on course) -> frames player -> green (Northbound -> 0°)
      const onCoursePlayer = LatLng(36.5660, -121.9470);
      final onCoursePlan = resolveHoleCameraPlan(
        pin: bothPins,
        playerPosition: onCoursePlayer,
        fallbackCenter: fallback,
        preferPlayerOrigin: true,
      );
      expect(onCoursePlan.hasBounds, isTrue);
      expect(onCoursePlan.rotationDegrees, closeTo(0.0, 0.5));

      // Player far off-course (50+ miles away) -> falls back to tee -> green (Eastbound -> -90°)
      const offCoursePlayer = LatLng(37.7749, -122.4194);
      final offCoursePlan = resolveHoleCameraPlan(
        pin: bothPins,
        playerPosition: offCoursePlayer,
        fallbackCenter: fallback,
        preferPlayerOrigin: true,
      );
      expect(offCoursePlan.hasBounds, isTrue);
      expect(offCoursePlan.rotationDegrees, closeTo(-90.0, 0.5));
    });

    test('resets rotation to 0° when no green pin is set', () {
      final plan = resolveHoleCameraPlan(
        pin: null,
        playerPosition: null,
        fallbackCenter: fallback,
      );
      expect(plan.hasBounds, isFalse);
      expect(plan.center, fallback);
      expect(plan.rotationDegrees, 0.0);
    });
  });
}
