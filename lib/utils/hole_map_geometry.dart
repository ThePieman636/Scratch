import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/course_hole_pin.dart';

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
/// accounting for the top frosted glass hole header, floating bottom dock,
/// bottom-left live yardage card, and right vertical icon rail.
EdgeInsets buildHoleCameraFitPadding({
  required EdgeInsets mediaPadding,
  required double bottomHudPadding,
  Size? viewportSize,
}) {
  var top = math.max(96.0, mediaPadding.top + 88.0);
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
