import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/course_hole_pin.dart';
import '../models/user_club.dart';
import '../services/location_service.dart' show metersToYardsFactor;
import '../services/weather_service.dart';
import 'caddie_planner.dart';
import 'plays_like_calculator.dart';

/// Mean spherical Earth radius in meters (WGS84 / IUGG).
const double _earthRadiusMeters = 6371008.8;

/// Standard concentric yardage rings radiating back from the green pin.
const List<int> defaultFairwayArcYards = <int>[100, 150, 200];

/// Half-angle (in degrees) of each fairway distance arc centered on the
/// green-to-tee corridor (72° total sweep).
const double defaultFairwayArcHalfSweepDegrees = 36.0;

/// Maximum yardage difference between Origin → Target carry distance and a
/// user's saved club distance to show a subtle club suggestion tag.
const int defaultClubSuggestionToleranceYards = 12;

/// Maximum distance (in yards) from the green for a player to be considered
/// "on course" when recentering the camera from player GPS to green.
const int maxOnCourseDistanceYards = 1500;

/// Maximum interactive zoom level allowed on the satellite hole map so players
/// can zoom closely into short Par 3s, greens, and bunkers.
const double holeMapMaxZoom = 22.0;

/// Highest native zoom level requested from the Esri World Imagery tile server.
/// Zoom levels above this scale zoom-19 tiles smoothly instead of going blank.
const int holeMapTileMaxNativeZoom = 19;

/// Maximum zoom level used by automatic hole camera framing.
const double holeMapAutoFitMaxZoom = 21.5;

/// Minimum zoom level used by automatic hole camera framing.
const double holeMapAutoFitMinZoom = 14.0;

/// Minimum lat/lng span (in degrees, ~44m) used when two points are identical
/// or nearly identical so [buildHoleBounds] never produces a degenerate box.
const double defaultMinHoleBoundsSpanDegrees = 0.0004;

/// Calculates the initial spherical compass bearing (forward azimuth) in
/// degrees `[0, 360)` from [from] to [to] (0° = North, 90° = East,
/// 180° = South, 270° = West).
double calculateCompassBearing(LatLng from, LatLng to) {
  if (from.latitude == to.latitude && from.longitude == to.longitude) {
    return 0.0;
  }

  final lat1 = from.latitudeInRad;
  final lat2 = to.latitudeInRad;
  final dLng = to.longitudeInRad - from.longitudeInRad;

  final y = math.sin(dLng) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLng);

  final bearingRad = math.atan2(y, x);
  final bearingDeg = (bearingRad * 180.0 / math.pi + 360.0) % 360.0;
  return bearingDeg == 360.0 ? 0.0 : bearingDeg;
}

/// Normalizes an angle in degrees into the canonical range `(-180, 180]`.
double normalizeRotationDegrees(double degrees) {
  var normalized = degrees % 360.0;
  if (normalized > 180.0) {
    normalized -= 360.0;
  } else if (normalized <= -180.0) {
    normalized += 360.0;
  }
  return normalized == 0.0 ? 0.0 : normalized;
}

/// Returns the shortest signed angular delta in `(-180, 180]` to rotate from
/// [fromDegrees] to [toDegrees].
double shortestAngleDeltaDegrees(double fromDegrees, double toDegrees) {
  return normalizeRotationDegrees(toDegrees - fromDegrees);
}

/// Computes the `FlutterMap` camera rotation in degrees `(-180, 180]` that
/// aligns the fairway vertically on screen with [origin] (tee or player) near
/// the bottom and [green] near the top.
///
/// In `flutter_map`, positive rotation rotates the map clockwise on screen, so
/// aligning compass bearing `B` straight up requires rotating by `-B`.
double calculateFairwayMapRotation(LatLng origin, LatLng green) {
  final bearing = calculateCompassBearing(origin, green);
  return normalizeRotationDegrees(-bearing);
}

/// Returns `true` when [player] GPS is positioned on or near the active hole
/// corridor defined by [tee] and [green], so auto-framing can include the
/// player's live marker without zooming out to distant clubhouses or holes.
bool isPlayerOnHole({
  required LatLng player,
  required LatLng tee,
  required LatLng green,
}) {
  final holeYards = calculateYardageBetween(
    startLat: tee.latitude,
    startLng: tee.longitude,
    endLat: green.latitude,
    endLng: green.longitude,
  );
  final distFromTee = calculateYardageBetween(
    startLat: player.latitude,
    startLng: player.longitude,
    endLat: tee.latitude,
    endLng: tee.longitude,
  );
  final distFromGreen = calculateYardageBetween(
    startLat: player.latitude,
    startLng: player.longitude,
    endLat: green.latitude,
    endLng: green.longitude,
  );

  final maxCombinedYards = math.max(
    (holeYards * 1.45).round(),
    holeYards + 120,
  );
  final maxGreenDistanceYards = math.max(holeYards + 80, 150);

  return (distFromTee + distFromGreen) <= maxCombinedYards &&
      distFromGreen <= maxGreenDistanceYards;
}

/// Builds a non-degenerate [LatLngBounds] containing [origin] and [green].
LatLngBounds buildHoleBounds(
  LatLng origin,
  LatLng green, {
  double minSpanDegrees = defaultMinHoleBoundsSpanDegrees,
}) {
  var minLat = math.min(origin.latitude, green.latitude);
  var maxLat = math.max(origin.latitude, green.latitude);
  var minLng = math.min(origin.longitude, green.longitude);
  var maxLng = math.max(origin.longitude, green.longitude);

  if (maxLat - minLat < minSpanDegrees) {
    final midLat = (minLat + maxLat) / 2;
    minLat = (midLat - minSpanDegrees / 2).clamp(-85.0, 85.0);
    maxLat = (midLat + minSpanDegrees / 2).clamp(-85.0, 85.0);
  }
  if (maxLng - minLng < minSpanDegrees) {
    final midLng = (minLng + maxLng) / 2;
    minLng = (midLng - minSpanDegrees / 2).clamp(-180.0, 180.0);
    maxLng = (midLng + minSpanDegrees / 2).clamp(-180.0, 180.0);
  }

  return LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
}

/// Computes balanced asymmetric HUD padding for [CameraFit.coordinates],
/// accounting for the top frosted glass hole header (plus comfortable room for
/// the green & tall red flagstick below it), floating bottom dock, bottom-left
/// live yardage card, and right vertical icon rail.
EdgeInsets buildHoleCameraFitPadding({
  required EdgeInsets mediaPadding,
  required double bottomHudPadding,
  Size? viewportSize,
}) {
  var top = math.max(148.0, mediaPadding.top + 140.0);
  var bottom = math.max(124.0, bottomHudPadding + 32.0);
  var left = 44.0;
  var right = 64.0;

  if (viewportSize != null &&
      viewportSize.height > 0 &&
      viewportSize.width > 0) {
    final maxVerticalPadding = viewportSize.height * 0.65;
    if (top + bottom > maxVerticalPadding) {
      final scale = maxVerticalPadding / (top + bottom);
      top *= scale;
      bottom *= scale;
    }
    final maxHorizontalPadding = viewportSize.width * 0.5;
    if (left + right > maxHorizontalPadding) {
      final scale = maxHorizontalPadding / (left + right);
      left *= scale;
      right *= scale;
    }
  }

  return EdgeInsets.only(top: top, bottom: bottom, left: left, right: right);
}

class HoleCameraPlan {
  final LatLng center;
  final double zoom;
  final double rotationDegrees;
  final double? bearingDegrees;
  final LatLngBounds? bounds;
  final List<LatLng> fitCoordinates;

  const HoleCameraPlan({
    required this.center,
    required this.zoom,
    required this.rotationDegrees,
    this.bearingDegrees,
    this.bounds,
    this.fitCoordinates = const [],
  });

  bool get hasBounds => bounds != null;
  bool get hasFitCoordinates => fitCoordinates.length >= 2;

  /// Builds a tight rotated [CameraFit.coordinates] framing plan when at least
  /// two hole coordinates are available.
  CameraFit? toCameraFit({
    required EdgeInsets padding,
    double maxZoom = holeMapAutoFitMaxZoom,
    double minZoom = holeMapAutoFitMinZoom,
  }) {
    if (!hasFitCoordinates) return null;
    return CameraFit.coordinates(
      coordinates: fitCoordinates,
      padding: padding,
      maxZoom: maxZoom,
      minZoom: minZoom,
    );
  }
}

/// Resolves how the map camera should frame the active hole.
///
/// - When [preferPlayerOrigin] is `false` (default auto-framing on hole load,
///   hole switch, or pin placement): prefers `teePosition -> greenPosition`,
///   including [playerPosition] in [HoleCameraPlan.fitCoordinates] whenever the
///   player is actively on-hole, and falling back to
///   `playerPosition -> greenPosition` when tee is unset.
/// - When [preferPlayerOrigin] is `true` (crosshair recenter): prefers
///   `playerPosition -> greenPosition` when the player is on the course (within
///   [maxOnCourseDistanceYards] of the green, or when no tee pin is set), and
///   otherwise frames `teePosition -> greenPosition`.
HoleCameraPlan resolveHoleCameraPlan({
  required CourseHolePin? pin,
  required LatLng? playerPosition,
  required LatLng fallbackCenter,
  bool preferPlayerOrigin = false,
  double defaultZoom = 17.5,
}) {
  final teePos = pin?.teePosition;
  final greenPos = pin?.greenPosition;

  if (greenPos != null) {
    LatLng? origin;
    var usingPlayerAsOrigin = false;
    if (preferPlayerOrigin) {
      if (playerPosition != null) {
        final yardsFromGreen = calculateYardageBetween(
          startLat: playerPosition.latitude,
          startLng: playerPosition.longitude,
          endLat: greenPos.latitude,
          endLng: greenPos.longitude,
        );
        if (yardsFromGreen <= maxOnCourseDistanceYards || teePos == null) {
          origin = playerPosition;
          usingPlayerAsOrigin = true;
        }
      }
      origin ??= teePos;
    } else {
      if (teePos != null) {
        origin = teePos;
      } else if (playerPosition != null) {
        origin = playerPosition;
        usingPlayerAsOrigin = true;
      }
    }

    if (origin != null) {
      final bearing = calculateCompassBearing(origin, greenPos);
      final rotation = normalizeRotationDegrees(-bearing);
      final bounds = buildHoleBounds(origin, greenPos);

      final coordinates = <LatLng>[origin, greenPos];
      if (!usingPlayerAsOrigin &&
          teePos != null &&
          playerPosition != null &&
          isPlayerOnHole(
            player: playerPosition,
            tee: teePos,
            green: greenPos,
          )) {
        coordinates.add(playerPosition);
      }

      return HoleCameraPlan(
        center: bounds.center,
        zoom: defaultZoom,
        rotationDegrees: rotation,
        bearingDegrees: bearing,
        bounds: bounds,
        fitCoordinates: List<LatLng>.unmodifiable(coordinates),
      );
    }

    return HoleCameraPlan(
      center: greenPos,
      zoom: defaultZoom,
      rotationDegrees: 0.0,
    );
  }

  if (preferPlayerOrigin && playerPosition != null) {
    return HoleCameraPlan(
      center: playerPosition,
      zoom: 18.0,
      rotationDegrees: 0.0,
    );
  }

  if (teePos != null) {
    return HoleCameraPlan(
      center: teePos,
      zoom: defaultZoom,
      rotationDegrees: 0.0,
    );
  }

  if (playerPosition != null) {
    return HoleCameraPlan(
      center: playerPosition,
      zoom: 18.0,
      rotationDegrees: 0.0,
    );
  }

  return HoleCameraPlan(
    center: fallbackCenter,
    zoom: defaultZoom,
    rotationDegrees: 0.0,
  );
}

/// Returns the geographic midpoint between [a] and [b].
LatLng computeMidpoint(LatLng a, LatLng b) {
  return LatLng(
    (a.latitude + b.latitude) / 2.0,
    (a.longitude + b.longitude) / 2.0,
  );
}

/// Computes the spherical geodesic destination point starting at [origin],
/// travelling [distanceYards] along compass [bearingDegrees] (0° = North,
/// 90° = East, 180° = South, 270° = West).
LatLng destinationPoint({
  required LatLng origin,
  required double distanceYards,
  required double bearingDegrees,
}) {
  if (distanceYards == 0.0) return origin;

  final distanceMeters = distanceYards / metersToYardsFactor;
  final angularDistance = distanceMeters / _earthRadiusMeters;
  final bearingRad = bearingDegrees * math.pi / 180.0;

  final lat1 = origin.latitudeInRad;
  final lng1 = origin.longitudeInRad;

  final sinLat1 = math.sin(lat1);
  final cosLat1 = math.cos(lat1);
  final sinDelta = math.sin(angularDistance);
  final cosDelta = math.cos(angularDistance);

  final sinLat2 =
      sinLat1 * cosDelta + cosLat1 * sinDelta * math.cos(bearingRad);
  final lat2 = math.asin(sinLat2.clamp(-1.0, 1.0));
  final lng2 =
      lng1 +
      math.atan2(
        math.sin(bearingRad) * sinDelta * cosLat1,
        cosDelta - sinLat1 * math.sin(lat2),
      );

  final normalizedLngDeg = ((lng2 * 180.0 / math.pi + 540.0) % 360.0) - 180.0;
  return LatLng(lat2 * 180.0 / math.pi, normalizedLngDeg);
}

/// Resolves the shot origin used for tap-to-measure reticle calculations:
/// uses live [playerPosition] when [isPlayerOnHole] is true (or when no tee
/// pin is set), and otherwise falls back to the hole's Tee pin.
LatLng? resolveMeasurementOrigin({
  required CourseHolePin? pin,
  required LatLng? playerPosition,
}) {
  final teePos = pin?.teePosition;
  final greenPos = pin?.greenPosition;

  if (playerPosition != null) {
    if (teePos != null && greenPos != null) {
      if (isPlayerOnHole(
        player: playerPosition,
        tee: teePos,
        green: greenPos,
      )) {
        return playerPosition;
      }
      return teePos;
    }
    if (teePos != null) {
      return teePos;
    }
    return playerPosition;
  }

  return teePos;
}

/// Finds the closest non-putter club from [clubs] whose saved `targetYardage`
/// is within [maxToleranceYards] of [targetYards].
///
/// On an exact distance-delta tie, prefers the club with the slightly longer
/// target yardage (or lower [UserClub.sortOrder]).
UserClub? findMatchingClubForDistance({
  required int targetYards,
  required List<UserClub> clubs,
  int maxToleranceYards = defaultClubSuggestionToleranceYards,
}) {
  if (targetYards <= 0 || clubs.isEmpty) return null;

  UserClub? bestClub;
  int? bestDelta;

  for (final club in clubs) {
    if (club.category == ClubCategory.putter) continue;
    final clubYards = club.targetYardage;
    if (clubYards == null || clubYards <= 0) continue;

    final delta = (clubYards - targetYards).abs();
    if (delta > maxToleranceYards) continue;

    if (bestClub == null || delta < bestDelta!) {
      bestClub = club;
      bestDelta = delta;
    } else if (delta == bestDelta) {
      final currentBestYards = bestClub.targetYardage!;
      if (clubYards > currentBestYards ||
          (clubYards == currentBestYards &&
              club.sortOrder < bestClub.sortOrder)) {
        bestClub = club;
      }
    }
  }

  return bestClub;
}

/// Dual-segment distance breakdown for an interactive fairway target reticle.
class TargetMeasurement {
  final LatLng target;
  final LatLng? origin;
  final LatLng? green;
  final int? originToTargetYards;
  final int? targetToGreenYards;
  final int? carryPlaysLikeYards;
  final int? approachPlaysLikeYards;
  final LatLng? originSegmentMidpoint;
  final LatLng? greenSegmentMidpoint;
  final UserClub? suggestedClub;
  final UserClub? suggestedApproachClub;
  final String? carryClubLabel;
  final String? approachClubLabel;

  const TargetMeasurement({
    required this.target,
    this.origin,
    this.green,
    this.originToTargetYards,
    this.targetToGreenYards,
    this.carryPlaysLikeYards,
    this.approachPlaysLikeYards,
    this.originSegmentMidpoint,
    this.greenSegmentMidpoint,
    this.suggestedClub,
    this.suggestedApproachClub,
    this.carryClubLabel,
    this.approachClubLabel,
  });

  bool get hasOriginSegment =>
      origin != null &&
      originToTargetYards != null &&
      originSegmentMidpoint != null;

  bool get hasGreenSegment =>
      green != null &&
      targetToGreenYards != null &&
      greenSegmentMidpoint != null;

  /// Effective carry yardage shown on the Origin → Target badge (Plays Like
  /// when available, otherwise raw GPS yardage).
  int? get effectiveCarryYards => carryPlaysLikeYards ?? originToTargetYards;

  /// Effective approach yardage shown on the Target → Green badge (Plays Like
  /// when available, otherwise raw GPS yardage).
  int? get effectiveApproachYards =>
      approachPlaysLikeYards ?? targetToGreenYards;

  /// Formats the Origin → Target inline badge label, appending the matched club
  /// name when available (e.g., `189y · 5i`).
  String? get carryLabel {
    final yards = effectiveCarryYards;
    if (yards == null) return null;
    final label = carryClubLabel ?? suggestedClub?.name;
    if (label == null || label.isEmpty) return '${yards}y';
    return '${yards}y · $label';
  }

  /// Formats the Target → Green approach badge label, appending the matched
  /// approach club name when available (e.g., `137y · 9i`).
  String? get approachLabel {
    final yards = effectiveApproachYards;
    if (yards == null) return null;
    final label = approachClubLabel ?? suggestedApproachClub?.name;
    if (label == null || label.isEmpty) return '${yards}y';
    return '${yards}y · $label';
  }
}

/// Calculates dual-segment yardages (`Origin → Target` and `Target → Green`),
/// badge midpoints, optional Plays Like adjustments, and My Bag club
/// suggestions for both segments around a tapped/dragged [target].
TargetMeasurement calculateTargetMeasurement({
  required LatLng target,
  required CourseHolePin? pin,
  required LatLng? playerPosition,
  List<UserClub> clubs = const <UserClub>[],
  int clubToleranceYards = defaultClubSuggestionToleranceYards,
  CourseWeather? weather,
  double? originElevationFeet,
  double? targetElevationFeet,
  double? greenElevationFeet,
  bool playsLikeEnabled = true,
}) {
  final origin = resolveMeasurementOrigin(
    pin: pin,
    playerPosition: playerPosition,
  );
  final green = pin?.greenPosition;

  final int? originToTargetYards = origin != null
      ? calculateYardageBetween(
          startLat: origin.latitude,
          startLng: origin.longitude,
          endLat: target.latitude,
          endLng: target.longitude,
        )
      : null;

  final int? targetToGreenYards = green != null
      ? calculateYardageBetween(
          startLat: target.latitude,
          startLng: target.longitude,
          endLat: green.latitude,
          endLng: green.longitude,
        )
      : null;

  int? carryPlaysLikeYards;
  if (playsLikeEnabled &&
      origin != null &&
      originToTargetYards != null &&
      originToTargetYards > 0) {
    final elevDiff = originElevationFeet != null && targetElevationFeet != null
        ? targetElevationFeet - originElevationFeet
        : null;
    if (weather != null || elevDiff != null) {
      final carryBearing = calculateCompassBearing(origin, target);
      carryPlaysLikeYards = PlaysLikeCalculator.calculate(
        actualYards: originToTargetYards,
        shotBearingDeg: carryBearing,
        elevationDiffFeet: elevDiff,
        weather: weather,
      ).playsLikeYards;
    }
  }

  int? approachPlaysLikeYards;
  if (playsLikeEnabled &&
      green != null &&
      targetToGreenYards != null &&
      targetToGreenYards > 0) {
    final elevDiff = targetElevationFeet != null && greenElevationFeet != null
        ? greenElevationFeet - targetElevationFeet
        : null;
    if (weather != null || elevDiff != null) {
      final approachBearing = calculateCompassBearing(target, green);
      approachPlaysLikeYards = PlaysLikeCalculator.calculate(
        actualYards: targetToGreenYards,
        shotBearingDeg: approachBearing,
        elevationDiffFeet: elevDiff,
        weather: weather,
      ).playsLikeYards;
    }
  }

  final int? carryLookupYards = carryPlaysLikeYards ?? originToTargetYards;
  final int? approachLookupYards = approachPlaysLikeYards ?? targetToGreenYards;

  final UserClub? suggestedClub = carryLookupYards != null
      ? findMatchingClubForDistance(
          targetYards: carryLookupYards,
          clubs: clubs,
          maxToleranceYards: clubToleranceYards,
        )
      : null;
  final CaddieClubMatch? carryMatch =
      suggestedClub == null && carryLookupYards != null
      ? CaddiePlanner.matchClub(
          actualYards: originToTargetYards!,
          playsLikeYards: carryPlaysLikeYards,
          clubs: clubs,
          maxToleranceYards: clubToleranceYards,
        )
      : null;
  final String? carryClubLabel =
      suggestedClub?.name ??
      (carryMatch != null && carryMatch.isShortPitch ? carryMatch.label : null);

  final UserClub? suggestedApproachClub = approachLookupYards != null
      ? findMatchingClubForDistance(
          targetYards: approachLookupYards,
          clubs: clubs,
          maxToleranceYards: clubToleranceYards,
        )
      : null;
  final CaddieClubMatch? approachMatch =
      suggestedApproachClub == null && approachLookupYards != null
      ? CaddiePlanner.matchClub(
          actualYards: targetToGreenYards!,
          playsLikeYards: approachPlaysLikeYards,
          clubs: clubs,
          maxToleranceYards: clubToleranceYards,
        )
      : null;
  final String? approachClubLabel =
      suggestedApproachClub?.name ??
      (approachMatch != null && approachMatch.isShortPitch
          ? approachMatch.label
          : null);

  return TargetMeasurement(
    target: target,
    origin: origin,
    green: green,
    originToTargetYards: originToTargetYards,
    targetToGreenYards: targetToGreenYards,
    carryPlaysLikeYards: carryPlaysLikeYards,
    approachPlaysLikeYards: approachPlaysLikeYards,
    originSegmentMidpoint: origin != null
        ? computeMidpoint(origin, target)
        : null,
    greenSegmentMidpoint: green != null ? computeMidpoint(target, green) : null,
    suggestedClub: suggestedClub,
    suggestedApproachClub: suggestedApproachClub,
    carryClubLabel: carryClubLabel,
    approachClubLabel: approachClubLabel,
  );
}

/// A single concentric fairway distance arc radiating back from a green pin.
class FairwayDistanceArc {
  final int yards;
  final List<LatLng> points;
  final LatLng labelPosition;

  const FairwayDistanceArc({
    required this.yards,
    required this.points,
    required this.labelPosition,
  });
}

/// Builds concentric distance arcs (default `100y`, `150y`, `200y`) radiating
/// back from [green] along the corridor toward [corridorOrigin] (falling back
/// to due south when no corridor origin is available).
List<FairwayDistanceArc> buildFairwayDistanceArcs({
  required LatLng green,
  LatLng? corridorOrigin,
  List<int> yardages = defaultFairwayArcYards,
  double halfSweepDegrees = defaultFairwayArcHalfSweepDegrees,
  int segments = 24,
}) {
  final double centerBearing;
  if (corridorOrigin != null &&
      (corridorOrigin.latitude != green.latitude ||
          corridorOrigin.longitude != green.longitude)) {
    centerBearing = calculateCompassBearing(green, corridorOrigin);
  } else {
    centerBearing = 180.0;
  }

  final safeSegments = math.max(segments, 4);
  final arcs = <FairwayDistanceArc>[];

  for (final yards in yardages) {
    if (yards <= 0) continue;
    final startBearing = centerBearing - halfSweepDegrees;
    final stepDegrees = (halfSweepDegrees * 2.0) / safeSegments;

    final points = <LatLng>[];
    for (var i = 0; i <= safeSegments; i++) {
      final bearing = (startBearing + stepDegrees * i + 360.0) % 360.0;
      points.add(
        destinationPoint(
          origin: green,
          distanceYards: yards.toDouble(),
          bearingDegrees: bearing,
        ),
      );
    }

    // Place label slightly toward the left side of the rotated fairway so it
    // stays clear of the centerline aiming line and the right icon rail.
    final labelBearing =
        (centerBearing + halfSweepDegrees * 0.65 + 360.0) % 360.0;
    final labelPosition = destinationPoint(
      origin: green,
      distanceYards: yards.toDouble(),
      bearingDegrees: labelBearing,
    );

    arcs.add(
      FairwayDistanceArc(
        yards: yards,
        points: List<LatLng>.unmodifiable(points),
        labelPosition: labelPosition,
      ),
    );
  }

  return List<FairwayDistanceArc>.unmodifiable(arcs);
}

/// Yardage readout resolved for the bottom-left HUD card, guarding against
/// nonsensical off-course distances (e.g., `45892y TO GREEN`).
class HoleYardageDisplay {
  final int? liveDistanceToGreen;
  final int? teeToGreenDistance;
  final int? frontDistanceYards;
  final int? backDistanceYards;
  final bool isUsingLiveGps;

  const HoleYardageDisplay({
    this.liveDistanceToGreen,
    this.teeToGreenDistance,
    this.frontDistanceYards,
    this.backDistanceYards,
    this.isUsingLiveGps = false,
  });
}

/// Resolves bottom-left yardage card distances for [pin] and [playerPosition].
///
/// - When both Tee and Green pins exist, uses live player GPS only while
///   [isPlayerOnHole] is true; otherwise falls back cleanly to `TEE → GREEN`
///   (and front/back green distances measured from Tee).
/// - When only a Green pin exists, uses live player GPS while within
///   [maxOnCourseDistanceYards] of the green.
HoleYardageDisplay resolveHoleYardageDisplay({
  required CourseHolePin? pin,
  required LatLng? playerPosition,
}) {
  final teePos = pin?.teePosition;
  final greenPos = pin?.greenPosition;

  if (pin == null || greenPos == null) {
    return const HoleYardageDisplay();
  }

  var useLiveGps = false;
  if (playerPosition != null) {
    if (teePos != null) {
      useLiveGps = isPlayerOnHole(
        player: playerPosition,
        tee: teePos,
        green: greenPos,
      );
    } else {
      final yardsFromGreen = pin.distanceToGreenYards(playerPosition);
      useLiveGps =
          yardsFromGreen != null && yardsFromGreen <= maxOnCourseDistanceYards;
    }
  }

  if (useLiveGps) {
    return HoleYardageDisplay(
      liveDistanceToGreen: pin.distanceToGreenYards(playerPosition!),
      teeToGreenDistance: pin.teeToGreenYards,
      frontDistanceYards: pin.distanceToGreenFrontYards(playerPosition),
      backDistanceYards: pin.distanceToGreenBackYards(playerPosition),
      isUsingLiveGps: true,
    );
  }

  return HoleYardageDisplay(
    liveDistanceToGreen: null,
    teeToGreenDistance: pin.teeToGreenYards,
    frontDistanceYards: teePos != null
        ? pin.distanceToGreenFrontYards(teePos)
        : null,
    backDistanceYards: teePos != null
        ? pin.distanceToGreenBackYards(teePos)
        : null,
    isUsingLiveGps: false,
  );
}
