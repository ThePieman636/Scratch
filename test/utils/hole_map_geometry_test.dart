import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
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

  group('resolveHoleCameraPlan & tight overzoom framing', () {
    const fallback = LatLng(36.5685, -121.9490);

    test('exposes unlocked overzoom constants for short holes and greens', () {
      expect(holeMapMaxZoom, 22.0);
      expect(holeMapTileMaxNativeZoom, 19);
      expect(holeMapAutoFitMaxZoom, 21.5);
    });

    test(
      'isPlayerOnHole identifies on-hole players and ignores distant GPS',
      () {
        // ~135-yard Par 3
        const tee = LatLng(36.5680, -121.9490);
        const green = LatLng(36.5691, -121.9490);

        // Standing near tee box or greenside bunker -> on-hole
        expect(
          isPlayerOnHole(
            player: const LatLng(36.5681, -121.9489),
            tee: tee,
            green: green,
          ),
          isTrue,
        );
        expect(
          isPlayerOnHole(
            player: const LatLng(36.5690, -121.9488),
            tee: tee,
            green: green,
          ),
          isTrue,
        );

        // Standing 450+ yards away at clubhouse -> NOT on-hole
        expect(
          isPlayerOnHole(
            player: const LatLng(36.5640, -121.9490),
            tee: tee,
            green: green,
          ),
          isFalse,
        );
      },
    );

    test(
      'auto-framing prefers tee -> green, includes on-hole player GPS, and falls back to player -> green',
      () {
        final bothPins = CourseHolePin(
          courseKey: 'pebble beach',
          holeNumber: 1,
          teeLat: 36.5680,
          teeLng: -121.9500,
          greenLat: 36.5680,
          greenLng: -121.9470,
        );
        const playerFarSouth = LatLng(36.5660, -121.9470);
        const playerOnFairway = LatLng(36.5681, -121.9485);

        final offHoleTeePlan = resolveHoleCameraPlan(
          pin: bothPins,
          playerPosition: playerFarSouth,
          fallbackCenter: fallback,
        );
        expect(offHoleTeePlan.hasBounds, isTrue);
        expect(offHoleTeePlan.hasFitCoordinates, isTrue);
        // Far-off-hole player is excluded so zoom stays tight on tee -> green.
        expect(offHoleTeePlan.fitCoordinates.length, 2);
        // Tee -> Green is due East (~90° bearing -> ~ -90° rotation)
        expect(offHoleTeePlan.rotationDegrees, closeTo(-90.0, 0.5));

        final onHoleTeePlan = resolveHoleCameraPlan(
          pin: bothPins,
          playerPosition: playerOnFairway,
          fallbackCenter: fallback,
        );
        expect(onHoleTeePlan.fitCoordinates.length, 3);
        expect(onHoleTeePlan.fitCoordinates, contains(playerOnFairway));
        expect(onHoleTeePlan.rotationDegrees, closeTo(-90.0, 0.5));

        // Without tee pin, falls back to player -> green (due North -> 0° rotation)
        final greenOnly = bothPins.copyWith(clearTee: true);
        final playerFallbackPlan = resolveHoleCameraPlan(
          pin: greenOnly,
          playerPosition: playerFarSouth,
          fallbackCenter: fallback,
        );
        expect(playerFallbackPlan.hasFitCoordinates, isTrue);
        expect(playerFallbackPlan.fitCoordinates.length, 2);
        expect(playerFallbackPlan.rotationDegrees, closeTo(0.0, 0.5));
      },
    );

    test(
      'short rotated diagonal Par 3 frames tightly with CameraFit.coordinates past zoom 19 up to 21.5',
      () {
        // ~110-yard diagonal Par 3 (NE bearing ~45°)
        final shortPar3 = CourseHolePin(
          courseKey: 'short par 3 links',
          holeNumber: 7,
          teeLat: 36.56800,
          teeLng: -121.94900,
          greenLat: 36.56865,
          greenLng: -121.94820,
        );

        final plan = resolveHoleCameraPlan(
          pin: shortPar3,
          playerPosition: null,
          fallbackCenter: fallback,
        );
        final padding = buildHoleCameraFitPadding(
          mediaPadding: const EdgeInsets.only(top: 44, bottom: 24),
          bottomHudPadding: 120,
          viewportSize: const Size(390, 844),
        );
        expect(padding.right, greaterThan(padding.left));
        expect(padding.bottom, greaterThan(padding.top));

        final cameraFit = plan.toCameraFit(padding: padding);
        expect(cameraFit, isA<FitCoordinates>());
        final fitCoords = cameraFit as FitCoordinates;
        expect(fitCoords.maxZoom, holeMapAutoFitMaxZoom);

        final baseCamera = MapCamera(
          crs: const Epsg3857(),
          center: plan.center,
          zoom: 17.0,
          rotation: plan.rotationDegrees,
          nonRotatedSize: const Size(390, 844),
          minZoom: 3.0,
          maxZoom: holeMapMaxZoom,
        );

        final fittedCoordsCamera = fitCoords.fit(baseCamera);
        final legacyBoundsCamera = CameraFit.bounds(
          bounds: plan.bounds!,
          padding: padding,
          maxZoom: holeMapAutoFitMaxZoom,
          minZoom: holeMapAutoFitMinZoom,
        ).fit(baseCamera);

        // Rotated CameraFit.coordinates zooms meaningfully tighter than axis-aligned CameraFit.bounds
        // and climbs past native zoom 19 into the crisp overzoom range (<= 21.5).
        expect(fittedCoordsCamera.zoom, greaterThan(19.0));
        expect(
          fittedCoordsCamera.zoom,
          lessThanOrEqualTo(holeMapAutoFitMaxZoom),
        );
        expect(
          fittedCoordsCamera.zoom,
          greaterThan(legacyBoundsCamera.zoom + 0.3),
        );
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
      expect(onCoursePlan.hasFitCoordinates, isTrue);
      expect(onCoursePlan.fitCoordinates, [
        onCoursePlayer,
        bothPins.greenPosition!,
      ]);
      expect(onCoursePlan.rotationDegrees, closeTo(0.0, 0.5));

      // Player far off-course (50+ miles away) -> falls back to tee -> green (Eastbound -> -90°)
      const offCoursePlayer = LatLng(37.7749, -122.4194);
      final offCoursePlan = resolveHoleCameraPlan(
        pin: bothPins,
        playerPosition: offCoursePlayer,
        fallbackCenter: fallback,
        preferPlayerOrigin: true,
      );
      expect(offCoursePlan.hasFitCoordinates, isTrue);
      expect(offCoursePlan.fitCoordinates, [
        bothPins.teePosition!,
        bothPins.greenPosition!,
      ]);
      expect(offCoursePlan.rotationDegrees, closeTo(-90.0, 0.5));
    });

    test('resets rotation to 0° when no green pin is set', () {
      final plan = resolveHoleCameraPlan(
        pin: null,
        playerPosition: null,
        fallbackCenter: fallback,
      );
      expect(plan.hasBounds, isFalse);
      expect(plan.hasFitCoordinates, isFalse);
      expect(plan.toCameraFit(padding: EdgeInsets.zero), isNull);
      expect(plan.center, fallback);
      expect(plan.rotationDegrees, 0.0);
    });
  });
}
