import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/course_hole_pin.dart';

/// Maximum distance (in yards) from the green for a player to be considered
/// "on course" when recentering the camera from player GPS to green.
const int maxOnCourseDistanceYards = 1500;

/// Minimum lat/lng span (in degrees, ~44m) used when two points are identical
/// or nearly identical so [CameraFit.bounds] never produces a degenerate box.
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

class HoleCameraPlan {
  final LatLng center;
  final double zoom;
  final double rotationDegrees;
  final double? bearingDegrees;
  final LatLngBounds? bounds;

  const HoleCameraPlan({
    required this.center,
    required this.zoom,
    required this.rotationDegrees,
    this.bearingDegrees,
    this.bounds,
  });

  bool get hasBounds => bounds != null;
}

/// Resolves how the map camera should frame the active hole.
///
/// - When [preferPlayerOrigin] is `false` (default auto-framing on hole load,
///   hole switch, or pin placement): prefers `teePosition -> greenPosition`,
///   falling back to `playerPosition -> greenPosition` when tee is unset.
/// - When [preferPlayerOrigin] is `true` (crosshair recenter): prefers
///   `playerPosition -> greenPosition` when the player is on the course (within
///   [maxOnCourseDistanceYards] of the green, or when no tee pin is set), and
///   otherwise frames `teePosition -> greenPosition`.
HoleCameraPlan resolveHoleCameraPlan({
  required CourseHolePin? pin,
  required LatLng? playerPosition,
  required LatLng fallbackCenter,
  bool preferPlayerOrigin = false,
  double defaultZoom = 17.0,
}) {
  final teePos = pin?.teePosition;
  final greenPos = pin?.greenPosition;

  if (greenPos != null) {
    LatLng? origin;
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
        }
      }
      origin ??= teePos;
    } else {
      origin = teePos ?? playerPosition;
    }

    if (origin != null) {
      final bearing = calculateCompassBearing(origin, greenPos);
      final rotation = normalizeRotationDegrees(-bearing);
      final bounds = buildHoleBounds(origin, greenPos);
      return HoleCameraPlan(
        center: bounds.center,
        zoom: defaultZoom,
        rotationDegrees: rotation,
        bearingDegrees: bearing,
        bounds: bounds,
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
      zoom: 17.5,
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
      zoom: 17.5,
      rotationDegrees: 0.0,
    );
  }

  return HoleCameraPlan(
    center: fallbackCenter,
    zoom: defaultZoom,
    rotationDegrees: 0.0,
  );
}
