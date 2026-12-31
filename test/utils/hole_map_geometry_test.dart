import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/models/user_club.dart';
import 'package:scratch/services/weather_service.dart';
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
        // Top padding clears the top Hole pill + full 48px red flagstick (~44 + 140 = 184).
        expect(padding.top, greaterThanOrEqualTo(180.0));
        expect(padding.bottom, greaterThanOrEqualTo(150.0));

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

  group('Target reticle dual-segment measurement & My Bag club matching', () {
    // Straight Northbound ~400-yard Par 4 (tee -> green)
    const tee = LatLng(36.5660, -121.9490);
    final green = destinationPoint(
      origin: tee,
      distanceYards: 400,
      bearingDegrees: 0,
    );
    final pin = CourseHolePin(
      courseKey: 'pebble beach',
      holeNumber: 1,
      teeLat: tee.latitude,
      teeLng: tee.longitude,
      greenLat: green.latitude,
      greenLng: green.longitude,
    );

    final sampleBag = <UserClub>[
      UserClub(
        id: 'c-driver',
        name: 'Driver',
        category: ClubCategory.wood,
        sortOrder: 10,
        targetYardage: 260,
      ),
      UserClub(
        id: 'c-6i',
        name: '6i',
        category: ClubCategory.iron,
        sortOrder: 110,
        targetYardage: 175,
      ),
      UserClub(
        id: 'c-7i',
        name: '7i',
        category: ClubCategory.iron,
        sortOrder: 120,
        targetYardage: 160,
      ),
      UserClub(
        id: 'c-pw',
        name: 'PW',
        category: ClubCategory.wedge,
        sortOrder: 150,
        targetYardage: 125,
      ),
      UserClub(
        id: 'c-putter',
        name: 'Putter',
        category: ClubCategory.putter,
        sortOrder: 190,
        targetYardage: 172,
      ),
      UserClub(
        id: 'c-unset',
        name: '3W',
        category: ClubCategory.wood,
        sortOrder: 20,
      ),
    ];

    test(
      'uses live player GPS when isPlayerOnHole is true, and falls back to Tee pin when off-hole or unavailable',
      () {
        // Player standing 100y down the fairway (on-hole)
        final onHolePlayer = destinationPoint(
          origin: tee,
          distanceYards: 100,
          bearingDegrees: 0,
        );
        // Target 272y from tee -> 172y from on-hole player, 128y to green
        final target = destinationPoint(
          origin: tee,
          distanceYards: 272,
          bearingDegrees: 0,
        );

        final onHoleMeasurement = calculateTargetMeasurement(
          target: target,
          pin: pin,
          playerPosition: onHolePlayer,
          clubs: sampleBag,
        );
        expect(onHoleMeasurement.origin, onHolePlayer);
        expect(onHoleMeasurement.hasOriginSegment, isTrue);
        expect(onHoleMeasurement.hasGreenSegment, isTrue);
        expect(onHoleMeasurement.originToTargetYards, closeTo(172, 1));
        expect(onHoleMeasurement.targetToGreenYards, closeTo(128, 1));
        expect(onHoleMeasurement.suggestedClub?.name, '6i');
        expect(
          onHoleMeasurement.carryLabel,
          '${onHoleMeasurement.originToTargetYards}y · 6i',
        );
        expect(onHoleMeasurement.suggestedApproachClub?.name, 'PW');
        expect(
          onHoleMeasurement.approachLabel,
          '${onHoleMeasurement.targetToGreenYards}y · PW',
        );
        expect(
          onHoleMeasurement.originSegmentMidpoint!.latitude,
          closeTo((onHolePlayer.latitude + target.latitude) / 2, 1e-6),
        );
        expect(
          onHoleMeasurement.greenSegmentMidpoint!.latitude,
          closeTo((target.latitude + green.latitude) / 2, 1e-6),
        );

        // Distant off-hole player (1 mile away) falls back to Tee pin
        const offHolePlayer = LatLng(36.5900, -121.9490);
        final teeFallback = calculateTargetMeasurement(
          target: target,
          pin: pin,
          playerPosition: offHolePlayer,
          clubs: sampleBag,
        );
        expect(teeFallback.origin, tee);
        expect(teeFallback.originToTargetYards, closeTo(272, 1));
        expect(teeFallback.targetToGreenYards, closeTo(128, 1));
        // 272y is 12y from Driver (260y) -> within default 12y margin
        expect(teeFallback.suggestedClub?.name, 'Driver');

        // Null GPS also falls back to Tee pin
        final noGps = calculateTargetMeasurement(
          target: target,
          pin: pin,
          playerPosition: null,
          clubs: sampleBag,
        );
        expect(noGps.origin, tee);
        expect(noGps.originToTargetYards, closeTo(272, 1));
      },
    );

    test(
      'applies Plays Like weather/slope adjustments to both reticle segments and switches back when playsLikeEnabled is false',
      () {
        // Northbound 400y hole; target 250y from tee -> 250y carry, 150y approach.
        final target = destinationPoint(
          origin: tee,
          distanceYards: 250,
          bearingDegrees: 0,
        );
        final headwind = CourseWeather(
          temperatureF: 70,
          windSpeedMph: 10, // +10% headwind (FROM North 0°)
          windDirectionDeg: 0,
          fetchedAt: DateTime.utc(2026, 6, 15, 14),
        );

        final playsLikeOn = calculateTargetMeasurement(
          target: target,
          pin: pin,
          playerPosition: null,
          clubs: sampleBag,
          weather: headwind,
          originElevationFeet: 100,
          targetElevationFeet: 100,
          greenElevationFeet: 118, // +18 ft (+6y) uphill on approach
          playsLikeEnabled: true,
        );
        // Carry: 250y + 10% wind = ~275y; Approach: 150y + 10% wind (+15y) + 6y uphill = ~171y -> 6i (175y)!
        expect(playsLikeOn.carryPlaysLikeYards, greaterThan(270));
        expect(playsLikeOn.approachPlaysLikeYards, inInclusiveRange(170, 173));
        expect(playsLikeOn.suggestedApproachClub?.name, '6i');
        expect(playsLikeOn.approachLabel, contains(' · 6i'));

        final playsLikeOff = calculateTargetMeasurement(
          target: target,
          pin: pin,
          playerPosition: null,
          clubs: sampleBag,
          weather: headwind,
          originElevationFeet: 100,
          targetElevationFeet: 100,
          greenElevationFeet: 118,
          playsLikeEnabled: false,
        );
        expect(playsLikeOff.carryPlaysLikeYards, isNull);
        expect(playsLikeOff.approachPlaysLikeYards, isNull);
        // Flat 150y matches 7i (160y) instead of 6i.
        expect(playsLikeOff.suggestedApproachClub?.name, '7i');
      },
    );

    test(
      'findMatchingClubForDistance matches closest non-putter within margin, breaks ties to longer club, and returns null outside margin',
      () {
        // 172y: Putter has exact 172y but is ignored; 6i (175y, delta 3) wins over 7i (160y, delta 12)
        final match172 = findMatchingClubForDistance(
          targetYards: 172,
          clubs: sampleBag,
        );
        expect(match172?.name, '6i');

        // Exact tie between 6i (175y) and 7i (160y) at 167.5 -> test at 168 (delta 7 vs 8) and 167/168 tie via custom list
        final tieClubs = <UserClub>[
          UserClub(
            id: 'tie-7i',
            name: '7i',
            category: ClubCategory.iron,
            sortOrder: 120,
            targetYardage: 160,
          ),
          UserClub(
            id: 'tie-6i',
            name: '6i',
            category: ClubCategory.iron,
            sortOrder: 110,
            targetYardage: 170,
          ),
        ];
        final tieMatch = findMatchingClubForDistance(
          targetYards: 165,
          clubs: tieClubs,
        );
        expect(tieMatch?.name, '6i');

        // 215y is > 12y from both Driver (260y) and 6i (175y) -> no suggestion
        final noMatch = findMatchingClubForDistance(
          targetYards: 215,
          clubs: sampleBag,
        );
        expect(noMatch, isNull);

        // Empty bag -> no suggestion
        expect(
          findMatchingClubForDistance(targetYards: 175, clubs: const []),
          isNull,
        );
      },
    );
  });

  group('Fairway concentric distance arcs (100y, 150y, 200y)', () {
    test(
      'generates 100y, 150y, and 200y arcs radiating back from green along tee corridor',
      () {
        // Eastbound Par 4 (tee due West of green)
        const tee = LatLng(36.5680, -121.9520);
        final green = destinationPoint(
          origin: tee,
          distanceYards: 380,
          bearingDegrees: 90,
        );

        final arcs = buildFairwayDistanceArcs(
          green: green,
          corridorOrigin: tee,
        );

        expect(arcs.map((a) => a.yards).toList(), [100, 150, 200]);

        final expectedBackBearing = calculateCompassBearing(green, tee);
        expect(expectedBackBearing, closeTo(270.0, 0.5));

        for (final arc in arcs) {
          expect(arc.points.length, 25);

          // Every coordinate along the arc sits at the exact nominal radius from the green.
          for (final pt in arc.points) {
            final yardsFromGreen = calculateYardageBetween(
              startLat: green.latitude,
              startLng: green.longitude,
              endLat: pt.latitude,
              endLng: pt.longitude,
            );
            expect(yardsFromGreen, closeTo(arc.yards, 1));
          }

          // Label position also sits on the arc at the exact nominal radius.
          final labelYardsFromGreen = calculateYardageBetween(
            startLat: green.latitude,
            startLng: green.longitude,
            endLat: arc.labelPosition.latitude,
            endLng: arc.labelPosition.longitude,
          );
          expect(labelYardsFromGreen, closeTo(arc.yards, 1));

          // Center point of the arc aligns straight back toward the tee corridor.
          final centerPt = arc.points[arc.points.length ~/ 2];
          final centerBearing = calculateCompassBearing(green, centerPt);
          expect(
            shortestAngleDeltaDegrees(expectedBackBearing, centerBearing).abs(),
            lessThan(1.0),
          );
        }
      },
    );
  });

  group('resolveHoleYardageDisplay (off-course yardage fallback)', () {
    const tee = LatLng(36.5660, -121.9490);
    final green = destinationPoint(
      origin: tee,
      distanceYards: 390,
      bearingDegrees: 0,
    );
    final greenFront = destinationPoint(
      origin: tee,
      distanceYards: 375,
      bearingDegrees: 0,
    );
    final greenBack = destinationPoint(
      origin: tee,
      distanceYards: 405,
      bearingDegrees: 0,
    );
    final pin = CourseHolePin(
      courseKey: 'pebble beach',
      holeNumber: 1,
      teeLat: tee.latitude,
      teeLng: tee.longitude,
      greenLat: green.latitude,
      greenLng: green.longitude,
      greenFrontPosition: greenFront,
      greenBackPosition: greenBack,
    );

    test(
      'uses live player GPS when on-hole and falls back to TEE -> GREEN when off-course',
      () {
        // On-hole player standing 150y from the green
        final onHolePlayer = destinationPoint(
          origin: green,
          distanceYards: 150,
          bearingDegrees: 180,
        );
        final onHoleDisplay = resolveHoleYardageDisplay(
          pin: pin,
          playerPosition: onHolePlayer,
        );
        expect(onHoleDisplay.isUsingLiveGps, isTrue);
        expect(onHoleDisplay.liveDistanceToGreen, closeTo(150, 1));
        expect(onHoleDisplay.frontDistanceYards, closeTo(135, 1));
        expect(onHoleDisplay.backDistanceYards, closeTo(165, 1));

        // Off-course player ~26 miles away (~45,000+ yards) -> falls back to TEE -> GREEN
        const offCoursePlayer = LatLng(36.9400, -121.9490);
        final offCourseDisplay = resolveHoleYardageDisplay(
          pin: pin,
          playerPosition: offCoursePlayer,
        );
        expect(offCourseDisplay.isUsingLiveGps, isFalse);
        expect(offCourseDisplay.liveDistanceToGreen, isNull);
        expect(offCourseDisplay.teeToGreenDistance, closeTo(390, 1));
        expect(offCourseDisplay.frontDistanceYards, closeTo(375, 1));
        expect(offCourseDisplay.backDistanceYards, closeTo(405, 1));

        // Green-only pin with far off-course GPS suppresses giant distance
        final greenOnly = pin.copyWith(clearTee: true);
        final greenOnlyOffCourse = resolveHoleYardageDisplay(
          pin: greenOnly,
          playerPosition: offCoursePlayer,
        );
        expect(greenOnlyOffCourse.isUsingLiveGps, isFalse);
        expect(greenOnlyOffCourse.liveDistanceToGreen, isNull);
        expect(greenOnlyOffCourse.teeToGreenDistance, isNull);
      },
    );
  });
}
