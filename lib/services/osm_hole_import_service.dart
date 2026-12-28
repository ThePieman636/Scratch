import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'location_course_search_service.dart'
    show osmUserAgent, overpassInterpreterUrl;

/// Default Overpass search radius (~1.5 km) around a course center for
/// importing mapped `golf=hole`, `golf=green`, and `golf=tee` geometries.
const int defaultOsmHoleImportRadiusMeters = 1500;

/// Maximum distance (in meters) from a `golf=hole` final coordinate to snap
/// to the centroid of a nearby `golf=green` polygon or node.
const double maxGreenPolygonSnapMeters = 60.0;

/// Represents a single hole imported from OpenStreetMap geometry.
class ImportedOsmHole {
  final int holeNumber;
  final LatLng teePosition;
  final LatLng greenPosition;
  final LatLng? greenFrontPosition;
  final LatLng? greenBackPosition;
  final bool snappedToGreenPolygon;
  final int? par;

  const ImportedOsmHole({
    required this.holeNumber,
    required this.teePosition,
    required this.greenPosition,
    this.greenFrontPosition,
    this.greenBackPosition,
    this.snappedToGreenPolygon = false,
    this.par,
  });
}

/// Computes the planar polygon centroid (shoelace formula) for a closed or open
/// ring of [LatLng] vertices, falling back to arithmetic mean for degenerate
/// or < 3 vertex geometries.
LatLng computePolygonCentroid(List<LatLng> vertices) {
  if (vertices.isEmpty) {
    throw ArgumentError('Polygon vertices cannot be empty.');
  }

  final ring = List<LatLng>.from(vertices);
  if (ring.length > 1 &&
      ring.first.latitude == ring.last.latitude &&
      ring.first.longitude == ring.last.longitude) {
    ring.removeLast();
  }

  if (ring.length == 1) return ring.first;
  if (ring.length == 2) {
    return LatLng(
      (ring[0].latitude + ring[1].latitude) / 2,
      (ring[0].longitude + ring[1].longitude) / 2,
    );
  }

  // Shift to local origin for numerical precision at lat/lng scales.
  final refLat = ring.first.latitude;
  final refLng = ring.first.longitude;
  var doubleArea = 0.0;
  var cx = 0.0;
  var cy = 0.0;

  for (var i = 0; i < ring.length; i++) {
    final p1 = ring[i];
    final p2 = ring[(i + 1) % ring.length];
    final x1 = p1.longitude - refLng;
    final y1 = p1.latitude - refLat;
    final x2 = p2.longitude - refLng;
    final y2 = p2.latitude - refLat;
    final cross = x1 * y2 - x2 * y1;
    doubleArea += cross;
    cx += (x1 + x2) * cross;
    cy += (y1 + y2) * cross;
  }

  if (doubleArea.abs() < 1e-14) {
    var sumLat = 0.0;
    var sumLng = 0.0;
    for (final p in ring) {
      sumLat += p.latitude;
      sumLng += p.longitude;
    }
    return LatLng(sumLat / ring.length, sumLng / ring.length);
  }

  final factor = 1.0 / (3.0 * doubleArea);
  return LatLng(refLat + cy * factor, refLng + cx * factor);
}

/// Ray-casting point-in-polygon test in lat/lng space.
bool isPointInPolygon(LatLng point, List<LatLng> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  final px = point.longitude;
  final py = point.latitude;

  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final xi = polygon[i].longitude;
    final yi = polygon[i].latitude;
    final xj = polygon[j].longitude;
    final yj = polygon[j].latitude;

    final intersects =
        ((yi > py) != (yj > py)) &&
        (px <
            (xj - xi) * (py - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
    if (intersects) {
      inside = !inside;
    }
  }
  return inside;
}

/// Computes front and back green coordinates along the [tee] -> [greenCenter]
/// approach line by projecting [greenPolygon] vertices onto that axis.
({LatLng front, LatLng back})? computeGreenFrontAndBack({
  required LatLng tee,
  required LatLng greenCenter,
  required List<LatLng> greenPolygon,
}) {
  if (greenPolygon.length < 3) return null;

  final cosLat = math.cos(greenCenter.latitude * math.pi / 180.0);
  if (cosLat.abs() < 1e-6) return null;

  final dx = (greenCenter.longitude - tee.longitude) * cosLat;
  final dy = greenCenter.latitude - tee.latitude;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 1e-9) return null;

  final ux = dx / len;
  final uy = dy / len;

  var minProj = double.infinity;
  var maxProj = double.negativeInfinity;

  for (final vertex in greenPolygon) {
    final vx = (vertex.longitude - greenCenter.longitude) * cosLat;
    final vy = vertex.latitude - greenCenter.latitude;
    final proj = vx * ux + vy * uy;
    if (proj < minProj) minProj = proj;
    if (proj > maxProj) maxProj = proj;
  }

  if (!minProj.isFinite || !maxProj.isFinite || (maxProj - minProj) < 1e-7) {
    return null;
  }

  final front = LatLng(
    greenCenter.latitude + uy * minProj,
    greenCenter.longitude + (ux * minProj) / cosLat,
  );
  final back = LatLng(
    greenCenter.latitude + uy * maxProj,
    greenCenter.longitude + (ux * maxProj) / cosLat,
  );
  return (front: front, back: back);
}

class _OsmGreenFeature {
  final LatLng centroid;
  final List<LatLng> polygon;
  final int? holeRef;

  const _OsmGreenFeature({
    required this.centroid,
    required this.polygon,
    this.holeRef,
  });

  bool get isPolygon => polygon.length >= 3;
}

class _OsmHoleCandidate {
  final int holeNumber;
  final LatLng rawTee;
  final LatLng rawGreen;
  final double distanceToCourseCenterMeters;
  final int? par;

  const _OsmHoleCandidate({
    required this.holeNumber,
    required this.rawTee,
    required this.rawGreen,
    required this.distanceToCourseCenterMeters,
    this.par,
  });
}

/// Queries OpenStreetMap Overpass around a golf course's center coordinates to
/// auto-import mapped hole tee & green pins (`golf=hole`, `golf=green`,
/// `golf=tee`).
///
/// Fails gracefully (returning an empty map and never throwing UI-blocking
/// errors) whenever Overpass times out, fails, or the course has no mapped holes.
class OsmHoleImportService {
  final http.Client _client;
  final String overpassUrl;
  final Duration timeout;

  final Map<String, Map<int, ImportedOsmHole>> _cache = {};

  OsmHoleImportService({
    http.Client? client,
    this.overpassUrl = overpassInterpreterUrl,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client();

  void clearCache() => _cache.clear();

  Map<String, String> _headers() {
    return <String, String>{
      'Accept': 'application/json',
      if (!kIsWeb) 'User-Agent': osmUserAgent,
    };
  }

  /// Fetches mapped OSM holes near ([latitude], [longitude]) within
  /// [radiusMeters] (default 1.5 km). Returns an empty map on any network error,
  /// timeout, or unmapped course.
  Future<Map<int, ImportedOsmHole>> fetchHolesNearCourse({
    required double latitude,
    required double longitude,
    int radiusMeters = defaultOsmHoleImportRadiusMeters,
  }) async {
    final cacheKey =
        '${latitude.toStringAsFixed(3)},${longitude.toStringAsFixed(3)}:$radiusMeters';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final overpassQuery =
        '''
[out:json][timeout:12];
(
  way["golf"="hole"](around:$radiusMeters,$latitude,$longitude);
  way["golf"="green"](around:$radiusMeters,$latitude,$longitude);
  node["golf"="green"](around:$radiusMeters,$latitude,$longitude);
  way["golf"="tee"](around:$radiusMeters,$latitude,$longitude);
  node["golf"="tee"](around:$radiusMeters,$latitude,$longitude);
);
out body geom;
''';

    try {
      final response = await _client
          .post(
            Uri.parse(overpassUrl),
            headers: _headers(),
            body: {'data': overpassQuery},
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        return const <int, ImportedOsmHole>{};
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const <int, ImportedOsmHole>{};
      }

      final parsed = parseOverpassHoles(
        decoded,
        courseCenterLat: latitude,
        courseCenterLng: longitude,
      );
      _cache[cacheKey] = parsed;
      return parsed;
    } catch (_) {
      // Fail gracefully without caching transient errors so later retries work.
      return const <int, ImportedOsmHole>{};
    }
  }

  /// Parses an Overpass JSON payload into hole-numbered [ImportedOsmHole]s,
  /// extracting `golf=hole` start/end coordinates and snapping green pins to
  /// surrounding or nearest `golf=green` polygon centroids.
  Map<int, ImportedOsmHole> parseOverpassHoles(
    Map<String, dynamic> decoded, {
    required double courseCenterLat,
    required double courseCenterLng,
  }) {
    final rawElements = decoded['elements'];
    if (rawElements is! List || rawElements.isEmpty) {
      return const <int, ImportedOsmHole>{};
    }

    final holeCandidates = <int, _OsmHoleCandidate>{};
    final greens = <_OsmGreenFeature>[];
    final teesByRef = <int, LatLng>{};

    for (final rawElement in rawElements) {
      if (rawElement is! Map) continue;
      final element = Map<String, dynamic>.from(rawElement);
      final tags = element['tags'] is Map
          ? Map<String, dynamic>.from(element['tags'] as Map)
          : const <String, dynamic>{};
      final golfTag = tags['golf']?.toString().trim().toLowerCase();
      if (golfTag == null) continue;

      if (golfTag == 'hole') {
        final holeNumber = _parseHoleRef(tags['ref']);
        if (holeNumber == null) continue;

        final coords = _extractGeometryCoords(element);
        if (coords.length < 2) continue;

        final rawTee = coords.first;
        final rawGreen = coords.last;
        final midLat = (rawTee.latitude + rawGreen.latitude) / 2;
        final midLng = (rawTee.longitude + rawGreen.longitude) / 2;
        final distanceToCenter = Geolocator.distanceBetween(
          courseCenterLat,
          courseCenterLng,
          midLat,
          midLng,
        );
        final par = _parsePar(tags['par']);

        final existing = holeCandidates[holeNumber];
        if (existing == null ||
            distanceToCenter < existing.distanceToCourseCenterMeters) {
          holeCandidates[holeNumber] = _OsmHoleCandidate(
            holeNumber: holeNumber,
            rawTee: rawTee,
            rawGreen: rawGreen,
            distanceToCourseCenterMeters: distanceToCenter,
            par: par,
          );
        }
      } else if (golfTag == 'green') {
        final coords = _extractGeometryCoords(element);
        final holeRef = _parseHoleRef(tags['ref']);
        if (coords.length >= 3) {
          greens.add(
            _OsmGreenFeature(
              centroid: computePolygonCentroid(coords),
              polygon: coords,
              holeRef: holeRef,
            ),
          );
        } else if (coords.isNotEmpty) {
          greens.add(
            _OsmGreenFeature(
              centroid: coords.first,
              polygon: coords,
              holeRef: holeRef,
            ),
          );
        } else {
          final point = _extractPointCoord(element);
          if (point != null) {
            greens.add(
              _OsmGreenFeature(
                centroid: point,
                polygon: const [],
                holeRef: holeRef,
              ),
            );
          }
        }
      } else if (golfTag == 'tee') {
        final holeRef = _parseHoleRef(tags['ref']);
        if (holeRef == null) continue;
        final coords = _extractGeometryCoords(element);
        final point = coords.length >= 3
            ? computePolygonCentroid(coords)
            : (coords.isNotEmpty ? coords.first : _extractPointCoord(element));
        if (point != null) {
          final existing = teesByRef[holeRef];
          if (existing == null) {
            teesByRef[holeRef] = point;
          } else {
            final existingDist = Geolocator.distanceBetween(
              courseCenterLat,
              courseCenterLng,
              existing.latitude,
              existing.longitude,
            );
            final candidateDist = Geolocator.distanceBetween(
              courseCenterLat,
              courseCenterLng,
              point.latitude,
              point.longitude,
            );
            if (candidateDist < existingDist) {
              teesByRef[holeRef] = point;
            }
          }
        }
      }
    }

    final result = <int, ImportedOsmHole>{};

    for (final entry in holeCandidates.entries) {
      final candidate = entry.value;
      final matchedGreen = _findMatchingGreen(
        rawGreen: candidate.rawGreen,
        holeNumber: candidate.holeNumber,
        greens: greens,
      );

      final greenPosition = matchedGreen?.centroid ?? candidate.rawGreen;
      final frontBack = matchedGreen != null && matchedGreen.isPolygon
          ? computeGreenFrontAndBack(
              tee: candidate.rawTee,
              greenCenter: greenPosition,
              greenPolygon: matchedGreen.polygon,
            )
          : null;

      result[candidate.holeNumber] = ImportedOsmHole(
        holeNumber: candidate.holeNumber,
        teePosition: candidate.rawTee,
        greenPosition: greenPosition,
        greenFrontPosition: frontBack?.front,
        greenBackPosition: frontBack?.back,
        snappedToGreenPolygon: matchedGreen != null && matchedGreen.isPolygon,
        par: candidate.par,
      );
    }

    // Bonus fallback: if a hole has both a ref-tagged golf=tee and golf=green
    // without a golf=hole centerline way, pair them cleanly.
    for (final green in greens) {
      final holeRef = green.holeRef;
      if (holeRef == null || result.containsKey(holeRef)) continue;
      final tee = teesByRef[holeRef];
      if (tee == null) continue;

      final frontBack = green.isPolygon
          ? computeGreenFrontAndBack(
              tee: tee,
              greenCenter: green.centroid,
              greenPolygon: green.polygon,
            )
          : null;

      result[holeRef] = ImportedOsmHole(
        holeNumber: holeRef,
        teePosition: tee,
        greenPosition: green.centroid,
        greenFrontPosition: frontBack?.front,
        greenBackPosition: frontBack?.back,
        snappedToGreenPolygon: green.isPolygon,
      );
    }

    return Map<int, ImportedOsmHole>.unmodifiable(result);
  }

  _OsmGreenFeature? _findMatchingGreen({
    required LatLng rawGreen,
    required int holeNumber,
    required List<_OsmGreenFeature> greens,
  }) {
    if (greens.isEmpty) return null;

    // 1. Prefer a golf=green polygon that directly surrounds the final node.
    for (final green in greens) {
      if (green.isPolygon && isPointInPolygon(rawGreen, green.polygon)) {
        return green;
      }
    }

    // 2. Otherwise snap to the nearest golf=green within maxGreenPolygonSnapMeters.
    _OsmGreenFeature? best;
    var bestDistance = double.infinity;

    for (final green in greens) {
      var minDist = Geolocator.distanceBetween(
        rawGreen.latitude,
        rawGreen.longitude,
        green.centroid.latitude,
        green.centroid.longitude,
      );

      for (final vertex in green.polygon) {
        final vertexDist = Geolocator.distanceBetween(
          rawGreen.latitude,
          rawGreen.longitude,
          vertex.latitude,
          vertex.longitude,
        );
        if (vertexDist < minDist) {
          minDist = vertexDist;
        }
      }

      if (minDist <= maxGreenPolygonSnapMeters) {
        // Give a slight tie-break preference to matching ref tags and polygons.
        final effectiveDist =
            minDist -
            (green.holeRef == holeNumber ? 5.0 : 0.0) -
            (green.isPolygon ? 2.0 : 0.0);
        if (effectiveDist < bestDistance) {
          bestDistance = effectiveDist;
          best = green;
        }
      }
    }

    return best;
  }

  int? _parseHoleRef(Object? rawRef) {
    final text = rawRef?.toString().trim();
    if (text == null || text.isEmpty) return null;
    final match = RegExp(r'^#?(\d{1,2})$').firstMatch(text);
    if (match == null) return null;
    final parsed = int.tryParse(match.group(1)!);
    if (parsed == null || parsed < 1 || parsed > 18) return null;
    return parsed;
  }

  int? _parsePar(Object? rawPar) {
    final text = rawPar?.toString().trim();
    if (text == null || text.isEmpty) return null;
    final parsed = int.tryParse(text);
    if (parsed == null || parsed < 3 || parsed > 6) return null;
    return parsed;
  }

  List<LatLng> _extractGeometryCoords(Map<String, dynamic> element) {
    final rawGeometry = element['geometry'];
    if (rawGeometry is! List) return const [];
    final coords = <LatLng>[];
    for (final point in rawGeometry) {
      if (point is! Map) continue;
      final lat = _asDouble(point['lat']);
      final lon = _asDouble(point['lon']);
      if (lat != null && lon != null) {
        coords.add(LatLng(lat, lon));
      }
    }
    return coords;
  }

  LatLng? _extractPointCoord(Map<String, dynamic> element) {
    final lat = _asDouble(element['lat']);
    final lon = _asDouble(element['lon']);
    if (lat != null && lon != null) return LatLng(lat, lon);

    final center = element['center'];
    if (center is Map) {
      final cLat = _asDouble(center['lat']);
      final cLon = _asDouble(center['lon']);
      if (cLat != null && cLon != null) return LatLng(cLat, cLon);
    }
    return null;
  }

  double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

final osmHoleImportServiceProvider = Provider<OsmHoleImportService>((ref) {
  return OsmHoleImportService();
});
