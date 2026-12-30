import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'location_course_search_service.dart'
    show nominatimSearchUrl, osmUserAgent, overpassInterpreterUrl;
import 'location_service.dart' show metersToYardsFactor;

/// Default Overpass search radius (~2 km) around a course center for
/// importing mapped `golf=hole`, `golf=green`, `golf=tee`, and enclosing
/// course relation/area geometries.
const int defaultOsmHoleImportRadiusMeters = 2000;

/// Backup public Overpass mirror queried automatically when the primary
/// Overpass server times out or returns 429 / 5xx / network errors.
const String overpassMirrorInterpreterUrl =
    'https://overpass.kumi.systems/api/interpreter';

/// Maximum distance (in meters) from a `golf=hole` final coordinate to snap
/// to the centroid of a nearby `golf=green` polygon or node.
const double maxGreenPolygonSnapMeters = 60.0;

/// Known scorecard expectation for a single hole used to disambiguate
/// multi-course complexes and guard against wrong-course imports.
typedef HoleScorecardExpectation = ({int? par, int? yards});

/// Outcome status of an OpenStreetMap hole import attempt so the UI can
/// distinguish genuinely unmapped courses from transient network failures.
enum OsmHoleImportStatus { success, unmapped, networkFailure }

/// Structured result returned by [OsmHoleImportService.fetchHolesNearCourseWithStatus].
class OsmHoleImportResult {
  final OsmHoleImportStatus status;
  final Map<int, ImportedOsmHole> holes;
  final LatLng? resolvedCourseCenter;

  const OsmHoleImportResult({
    required this.status,
    required this.holes,
    this.resolvedCourseCenter,
  });

  bool get isNetworkFailure => status == OsmHoleImportStatus.networkFailure;
  bool get hasHoles => holes.isNotEmpty;
}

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

const Set<String> _genericCourseFillerWords = <String>{
  'golf',
  'course',
  'club',
  'country',
  'links',
  'resort',
  'the',
  'at',
  'of',
};

/// Normalizes a golf course name into distinctive lowercase tokens by
/// stripping apostrophes/punctuation and removing generic filler words
/// ("golf", "course", "club", "country club", etc.).
List<String> normalizeCourseNameTokens(String rawName) {
  final lower = rawName.trim().toLowerCase();
  if (lower.isEmpty) return const <String>[];

  // Strip apostrophes/smart quotes before splitting so "Dye's" -> "dyes".
  final withoutApostrophes = lower.replaceAll(RegExp(r"['’`]"), '');
  // Remove explicit "country club" phrase and replace punctuation with spaces.
  final cleaned = withoutApostrophes
      .replaceAll(RegExp(r'\bcountry\s+club\b'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  if (cleaned.isEmpty) return const <String>[];

  final tokens = cleaned
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty && !_genericCourseFillerWords.contains(t))
      .toList();

  return tokens;
}

bool _tokensFuzzyEqual(String a, String b) {
  if (a == b) return true;
  if (a.length >= 3 && b.length >= 3) {
    if ('${a}s' == b || '${b}s' == a) return true;
  }
  return false;
}

/// Computes a fuzzy similarity score in `[-0.85, 1.0]` between the active
/// [targetCourseName] and an OSM [candidateCourseName].
///
/// - `1.0` = exact normalized match
/// - `0.85..0.95` = one name's distinctive tokens are fully contained in the other
/// - `(0.0, 0.85)` = partial token overlap (Dice/F1 score)
/// - `< 0.0` = explicit different-course conflict (e.g., "Stadium" vs. "Dye's Valley")
/// - `0.0` = neutral / insufficient tokens to judge
double scoreCourseNameMatch(
  String targetCourseName,
  String candidateCourseName,
) {
  final targetTokens = normalizeCourseNameTokens(targetCourseName);
  final candidateTokens = normalizeCourseNameTokens(candidateCourseName);
  if (targetTokens.isEmpty || candidateTokens.isEmpty) return 0.0;

  if (targetTokens.join(' ') == candidateTokens.join(' ')) {
    return 1.0;
  }

  var targetMatches = 0;
  for (final t in targetTokens) {
    if (candidateTokens.any((c) => _tokensFuzzyEqual(t, c))) {
      targetMatches++;
    }
  }

  var candidateMatches = 0;
  for (final c in candidateTokens) {
    if (targetTokens.any((t) => _tokensFuzzyEqual(c, t))) {
      candidateMatches++;
    }
  }

  if (targetMatches == 0 || candidateMatches == 0) {
    // Both names have distinctive tokens and share nothing -> different course.
    return -0.85;
  }

  final allTargetInCandidate = targetMatches == targetTokens.length;
  final allCandidateInTarget = candidateMatches == candidateTokens.length;
  if (allTargetInCandidate && allCandidateInTarget) {
    return 1.0;
  }
  if (allTargetInCandidate || allCandidateInTarget) {
    // E.g. "Dye's Valley" inside "TPC Sawgrass - Dye's Valley Course"
    return 0.90;
  }

  // Partial overlap (e.g., both share "tpc sawgrass", but one has "stadium"
  // and the other has "dyes valley").
  final dice =
      (targetMatches + candidateMatches) /
      (targetTokens.length + candidateTokens.length);
  final unmatchedTarget = targetTokens.length - targetMatches;
  final unmatchedCandidate = candidateTokens.length - candidateMatches;
  if (unmatchedTarget > 0 && unmatchedCandidate > 0 && dice <= 0.55) {
    // Shared resort prefix with conflicting course sub-names.
    return -0.35;
  }
  return (dice * 0.80).clamp(0.0, 0.80);
}

/// Returns `true` when an OSM hole candidate is wildly incompatible with the
/// known scorecard expectation (e.g. Par 3 vs >350y way, Par 5 vs <300y way,
/// 2+ stroke par difference, or >45% AND >100y yardage discrepancy).
bool isCandidateIncompatibleWithScorecard({
  required int measuredYards,
  required int? osmPar,
  required HoleScorecardExpectation? expected,
}) {
  if (expected == null) return false;

  final expectedPar = expected.par;
  final expectedYards = expected.yards;

  if (expectedPar != null) {
    if (osmPar != null && (osmPar - expectedPar).abs() >= 2) {
      return true;
    }
    if (expectedPar == 3 && measuredYards > 350) {
      return true;
    }
    if (expectedPar == 5 && measuredYards < 300) {
      return true;
    }
  }

  if (expectedYards != null && expectedYards > 0) {
    final diff = (measuredYards - expectedYards).abs();
    final pct = diff / expectedYards;
    if (pct > 0.45 && diff > 100) {
      return true;
    }
  }

  return false;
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

class _OsmCourseArea {
  final List<String> names;
  final List<LatLng> polygon;

  const _OsmCourseArea({required this.names, required this.polygon});
}

class _OsmHoleCandidate {
  final int? wayId;
  final int holeNumber;
  final LatLng rawTee;
  final LatLng rawGreen;
  final LatLng midpoint;
  final int measuredYards;
  final double distanceToCourseCenterMeters;
  final int? par;
  final List<String> inlineCourseNames;

  const _OsmHoleCandidate({
    required this.wayId,
    required this.holeNumber,
    required this.rawTee,
    required this.rawGreen,
    required this.midpoint,
    required this.measuredYards,
    required this.distanceToCourseCenterMeters,
    this.par,
    this.inlineCourseNames = const <String>[],
  });
}

class _ScoredHoleCandidate {
  final _OsmHoleCandidate candidate;
  final double intrinsicScore;
  final double nameMatchScore;

  const _ScoredHoleCandidate({
    required this.candidate,
    required this.intrinsicScore,
    required this.nameMatchScore,
  });
}

/// Queries OpenStreetMap Overpass around a golf course's center coordinates to
/// auto-import mapped hole tee & green pins (`golf=hole`, `golf=green`,
/// `golf=tee`) with multi-course disambiguation, scorecard mismatch guards,
/// Nominatim geocoding fallback, and Overpass mirror resilience.
class OsmHoleImportService {
  final http.Client _client;
  final String overpassUrl;
  final List<String> fallbackOverpassUrls;
  final String nominatimUrl;
  final Duration timeout;

  final Map<String, OsmHoleImportResult> _cache = {};
  final Map<String, LatLng?> _geocodeCache = {};

  OsmHoleImportService({
    http.Client? client,
    this.overpassUrl = overpassInterpreterUrl,
    this.fallbackOverpassUrls = const <String>[overpassMirrorInterpreterUrl],
    this.nominatimUrl = nominatimSearchUrl,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client();

  void clearCache() {
    _cache.clear();
    _geocodeCache.clear();
  }

  Map<String, String> _headers() {
    return <String, String>{
      'Accept': 'application/json',
      if (!kIsWeb) 'User-Agent': osmUserAgent,
    };
  }

  /// Fetches mapped OSM holes near ([latitude], [longitude]) within
  /// [radiusMeters] (default 2 km). Returns an empty map on any network error,
  /// timeout, or unmapped course.
  Future<Map<int, ImportedOsmHole>> fetchHolesNearCourse({
    required double latitude,
    required double longitude,
    String? courseName,
    Map<int, HoleScorecardExpectation>? holeExpectations,
    int radiusMeters = defaultOsmHoleImportRadiusMeters,
  }) async {
    final result = await fetchHolesNearCourseWithStatus(
      latitude: latitude,
      longitude: longitude,
      courseName: courseName,
      holeExpectations: holeExpectations,
      radiusMeters: radiusMeters,
    );
    return result.holes;
  }

  /// Fetches mapped OSM holes and returns an [OsmHoleImportResult] that
  /// distinguishes [OsmHoleImportStatus.unmapped] from
  /// [OsmHoleImportStatus.networkFailure].
  ///
  /// When [latitude] or [longitude] is missing and [courseName] is provided,
  /// geocodes the course via Nominatim first.
  Future<OsmHoleImportResult> fetchHolesNearCourseWithStatus({
    double? latitude,
    double? longitude,
    String? courseName,
    Map<int, HoleScorecardExpectation>? holeExpectations,
    int radiusMeters = defaultOsmHoleImportRadiusMeters,
  }) async {
    double? resolvedLat = latitude;
    double? resolvedLng = longitude;

    if (resolvedLat == null || resolvedLng == null) {
      final trimmedName = courseName?.trim() ?? '';
      if (trimmedName.isEmpty) {
        return const OsmHoleImportResult(
          status: OsmHoleImportStatus.unmapped,
          holes: <int, ImportedOsmHole>{},
        );
      }
      final geocodeResult = await _geocodeCourseByName(trimmedName);
      if (geocodeResult.networkError) {
        return const OsmHoleImportResult(
          status: OsmHoleImportStatus.networkFailure,
          holes: <int, ImportedOsmHole>{},
        );
      }
      if (geocodeResult.center == null) {
        return const OsmHoleImportResult(
          status: OsmHoleImportStatus.unmapped,
          holes: <int, ImportedOsmHole>{},
        );
      }
      resolvedLat = geocodeResult.center!.latitude;
      resolvedLng = geocodeResult.center!.longitude;
    }

    final cacheKey = _buildCacheKey(
      latitude: resolvedLat,
      longitude: resolvedLng,
      radiusMeters: radiusMeters,
      courseName: courseName,
      holeExpectations: holeExpectations,
    );
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final overpassQuery =
        '''
[out:json][timeout:14];
(
  way["golf"="hole"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  way["golf"="green"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  node["golf"="green"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  way["golf"="tee"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  node["golf"="tee"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  way["leisure"="golf_course"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  relation["leisure"="golf_course"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  relation["type"="sport"]["sport"="golf"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  relation["type"="golf"](around:$radiusMeters,$resolvedLat,$resolvedLng);
  relation["route"="golf"](around:$radiusMeters,$resolvedLat,$resolvedLng);
);
out body geom;
''';

    final endpoints = <String>[
      overpassUrl,
      ...fallbackOverpassUrls.where((url) => url != overpassUrl),
    ];

    Map<String, dynamic>? decodedPayload;
    for (final endpoint in endpoints) {
      final responsePayload = await _queryOverpassEndpoint(
        endpoint: endpoint,
        query: overpassQuery,
      );
      if (responsePayload != null) {
        decodedPayload = responsePayload;
        break;
      }
    }

    if (decodedPayload == null) {
      // Do not cache transient network failures so Retry import works cleanly.
      return const OsmHoleImportResult(
        status: OsmHoleImportStatus.networkFailure,
        holes: <int, ImportedOsmHole>{},
      );
    }

    final parsed = parseOverpassHoles(
      decodedPayload,
      courseCenterLat: resolvedLat,
      courseCenterLng: resolvedLng,
      courseName: courseName,
      holeExpectations: holeExpectations,
    );
    final result = OsmHoleImportResult(
      status: parsed.isNotEmpty
          ? OsmHoleImportStatus.success
          : OsmHoleImportStatus.unmapped,
      holes: parsed,
      resolvedCourseCenter: LatLng(resolvedLat, resolvedLng),
    );
    _cache[cacheKey] = result;
    return result;
  }

  Future<Map<String, dynamic>?> _queryOverpassEndpoint({
    required String endpoint,
    required String query,
  }) async {
    try {
      final response = await _client
          .post(Uri.parse(endpoint), headers: _headers(), body: {'data': query})
          .timeout(timeout);

      if (response.statusCode != 200) {
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  Future<({LatLng? center, bool networkError})> _geocodeCourseByName(
    String courseName,
  ) async {
    final cacheKey = courseName.trim().toLowerCase();
    if (_geocodeCache.containsKey(cacheKey)) {
      return (center: _geocodeCache[cacheKey], networkError: false);
    }

    final hasGolfWord = cacheKey.contains('golf');
    final query = hasGolfWord ? courseName.trim() : '${courseName.trim()} golf';
    final uri = Uri.parse(nominatimUrl).replace(
      queryParameters: <String, String>{
        'format': 'json',
        'limit': '5',
        'q': query,
      },
    );

    try {
      final response = await _client
          .get(uri, headers: _headers())
          .timeout(timeout);
      if (response.statusCode != 200) {
        return (center: null, networkError: true);
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return (center: null, networkError: true);
      }

      LatLng? bestPoint;
      var bestScore = double.negativeInfinity;
      for (final rawItem in decoded) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final lat = _asDouble(item['lat']);
        final lon = _asDouble(item['lon']);
        if (lat == null || lon == null) continue;

        final osmClass = item['class']?.toString().toLowerCase() ?? '';
        final osmType = item['type']?.toString().toLowerCase() ?? '';
        final displayName = item['display_name']?.toString() ?? '';

        var score = 0.0;
        if (osmClass == 'leisure' && osmType == 'golf_course') {
          score += 50.0;
        }
        score += scoreCourseNameMatch(courseName, displayName) * 30.0;
        if (score > bestScore) {
          bestScore = score;
          bestPoint = LatLng(lat, lon);
        }
      }

      _geocodeCache[cacheKey] = bestPoint;
      return (center: bestPoint, networkError: false);
    } catch (_) {
      return (center: null, networkError: true);
    }
  }

  /// Parses an Overpass JSON payload into hole-numbered [ImportedOsmHole]s,
  /// disambiguating multi-course complexes via fuzzy course-name matching
  /// across relations/areas/tags, scorecard par & yardage comparison, spatial
  /// continuity across adjacent holes, and a mismatch guard.
  Map<int, ImportedOsmHole> parseOverpassHoles(
    Map<String, dynamic> decoded, {
    required double courseCenterLat,
    required double courseCenterLng,
    String? courseName,
    Map<int, HoleScorecardExpectation>? holeExpectations,
  }) {
    final rawElements = decoded['elements'];
    if (rawElements is! List || rawElements.isEmpty) {
      return const <int, ImportedOsmHole>{};
    }

    final candidatesByHole = <int, List<_OsmHoleCandidate>>{};
    final greens = <_OsmGreenFeature>[];
    final teesByRef = <int, List<LatLng>>{};
    final wayIdToCourseNames = <int, List<String>>{};
    final courseAreas = <_OsmCourseArea>[];

    // First pass: collect course relations/areas, hole candidates, greens, tees.
    for (final rawElement in rawElements) {
      if (rawElement is! Map) continue;
      final element = Map<String, dynamic>.from(rawElement);
      final elementType = element['type']?.toString().toLowerCase();
      final tags = element['tags'] is Map
          ? Map<String, dynamic>.from(element['tags'] as Map)
          : const <String, dynamic>{};

      if (_isCourseRelationOrArea(elementType, tags)) {
        final names = _extractCourseNamesFromTags(tags);
        if (names.isNotEmpty) {
          if (elementType == 'relation') {
            final rawMembers = element['members'];
            if (rawMembers is List) {
              for (final rawMember in rawMembers) {
                if (rawMember is! Map) continue;
                final member = Map<String, dynamic>.from(rawMember);
                final memberType = member['type']?.toString().toLowerCase();
                final memberRef = _asInt(member['ref']);
                if (memberType == 'way' && memberRef != null) {
                  (wayIdToCourseNames[memberRef] ??= <String>[]).addAll(names);
                }
                final role = member['role']?.toString().toLowerCase() ?? '';
                if (memberType == 'way' && (role.isEmpty || role == 'outer')) {
                  final memberCoords = _extractGeometryCoords(member);
                  if (memberCoords.length >= 3) {
                    courseAreas.add(
                      _OsmCourseArea(names: names, polygon: memberCoords),
                    );
                  }
                }
              }
            }
          } else if (elementType == 'way') {
            final polygon = _extractGeometryCoords(element);
            if (polygon.length >= 3) {
              courseAreas.add(_OsmCourseArea(names: names, polygon: polygon));
            }
          }
        }
      }

      final golfTag = tags['golf']?.toString().trim().toLowerCase();
      if (golfTag == null) continue;

      if (golfTag == 'hole') {
        final holeNumber = _parseHoleRef(tags['ref']);
        if (holeNumber == null) continue;

        final coords = _extractGeometryCoords(element);
        if (coords.length < 2) continue;

        final rawTee = coords.first;
        final rawGreen = coords.last;
        final midpoint = LatLng(
          (rawTee.latitude + rawGreen.latitude) / 2,
          (rawTee.longitude + rawGreen.longitude) / 2,
        );
        final distanceToCenter = Geolocator.distanceBetween(
          courseCenterLat,
          courseCenterLng,
          midpoint.latitude,
          midpoint.longitude,
        );
        final measuredMeters = Geolocator.distanceBetween(
          rawTee.latitude,
          rawTee.longitude,
          rawGreen.latitude,
          rawGreen.longitude,
        );
        final measuredYards = (measuredMeters * metersToYardsFactor).round();
        final par = _parsePar(tags['par']);

        (candidatesByHole[holeNumber] ??= <_OsmHoleCandidate>[]).add(
          _OsmHoleCandidate(
            wayId: _asInt(element['id']),
            holeNumber: holeNumber,
            rawTee: rawTee,
            rawGreen: rawGreen,
            midpoint: midpoint,
            measuredYards: measuredYards,
            distanceToCourseCenterMeters: distanceToCenter,
            par: par,
            inlineCourseNames: _extractHoleInlineCourseNames(tags),
          ),
        );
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
          (teesByRef[holeRef] ??= <LatLng>[]).add(point);
        }
      }
    }

    // Second pass: score candidates using fuzzy course name matching, scorecard
    // par/yardage matching, mismatch guard, and center proximity.
    final scoredByHole = <int, List<_ScoredHoleCandidate>>{};
    final trimmedCourseName = courseName?.trim() ?? '';

    for (final entry in candidatesByHole.entries) {
      final holeNumber = entry.key;
      final expected = holeExpectations?[holeNumber];
      final scoredList = <_ScoredHoleCandidate>[];

      for (final candidate in entry.value) {
        if (isCandidateIncompatibleWithScorecard(
          measuredYards: candidate.measuredYards,
          osmPar: candidate.par,
          expected: expected,
        )) {
          continue;
        }

        final associatedNames = _collectCandidateCourseNames(
          candidate: candidate,
          wayIdToCourseNames: wayIdToCourseNames,
          courseAreas: courseAreas,
        );

        final nameMatchScore = _bestCourseNameScore(
          targetCourseName: trimmedCourseName,
          candidateNames: associatedNames,
        );

        final intrinsicScore = _scoreCandidateIntrinsic(
          candidate: candidate,
          nameMatchScore: nameMatchScore,
          expected: expected,
        );

        scoredList.add(
          _ScoredHoleCandidate(
            candidate: candidate,
            intrinsicScore: intrinsicScore,
            nameMatchScore: nameMatchScore,
          ),
        );
      }

      if (scoredList.isNotEmpty) {
        scoredList.sort((a, b) => b.intrinsicScore.compareTo(a.intrinsicScore));
        scoredByHole[holeNumber] = scoredList;
      }
    }

    // Third pass: identify high-confidence anchor holes so spatial continuity
    // can cleanly disambiguate any remaining multi-course collisions.
    final selectedCandidates = <int, _OsmHoleCandidate>{};
    final ambiguousHoles = <int>[];

    for (final entry in scoredByHole.entries) {
      final holeNumber = entry.key;
      final scoredList = entry.value;
      if (scoredList.length == 1) {
        selectedCandidates[holeNumber] = scoredList.first.candidate;
      } else {
        final lead =
            scoredList[0].intrinsicScore - scoredList[1].intrinsicScore;
        if (lead >= 35.0 || scoredList[0].nameMatchScore >= 0.85) {
          selectedCandidates[holeNumber] = scoredList.first.candidate;
        } else {
          ambiguousHoles.add(holeNumber);
        }
      }
    }

    // Resolve ambiguous holes using adjacent-hole continuity + cluster centroid.
    ambiguousHoles.sort();
    for (final holeNumber in ambiguousHoles) {
      final scoredList = scoredByHole[holeNumber]!;
      _OsmHoleCandidate bestCandidate = scoredList.first.candidate;
      var bestTotalScore = double.negativeInfinity;

      for (final item in scoredList) {
        final continuityBonus = _computeSpatialContinuityBonus(
          candidate: item.candidate,
          anchors: selectedCandidates,
        );
        final totalScore = item.intrinsicScore + continuityBonus;
        if (totalScore > bestTotalScore) {
          bestTotalScore = totalScore;
          bestCandidate = item.candidate;
        }
      }
      selectedCandidates[holeNumber] = bestCandidate;
    }

    // Build final ImportedOsmHole map with green polygon snapping & front/back.
    final result = <int, ImportedOsmHole>{};
    for (final entry in selectedCandidates.entries) {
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
    // without a golf=hole centerline way, pair the best compatible ones.
    for (final green in greens) {
      final holeRef = green.holeRef;
      if (holeRef == null || result.containsKey(holeRef)) continue;
      final candidateTees = teesByRef[holeRef];
      if (candidateTees == null || candidateTees.isEmpty) continue;

      LatLng? bestTee;
      var bestTeeDist = double.infinity;
      final expected = holeExpectations?[holeRef];

      for (final tee in candidateTees) {
        final yards =
            (Geolocator.distanceBetween(
                      tee.latitude,
                      tee.longitude,
                      green.centroid.latitude,
                      green.centroid.longitude,
                    ) *
                    metersToYardsFactor)
                .round();
        if (isCandidateIncompatibleWithScorecard(
          measuredYards: yards,
          osmPar: null,
          expected: expected,
        )) {
          continue;
        }
        final distToCenter = Geolocator.distanceBetween(
          courseCenterLat,
          courseCenterLng,
          (tee.latitude + green.centroid.latitude) / 2,
          (tee.longitude + green.centroid.longitude) / 2,
        );
        if (distToCenter < bestTeeDist) {
          bestTeeDist = distToCenter;
          bestTee = tee;
        }
      }

      if (bestTee == null) continue;

      final frontBack = green.isPolygon
          ? computeGreenFrontAndBack(
              tee: bestTee,
              greenCenter: green.centroid,
              greenPolygon: green.polygon,
            )
          : null;

      result[holeRef] = ImportedOsmHole(
        holeNumber: holeRef,
        teePosition: bestTee,
        greenPosition: green.centroid,
        greenFrontPosition: frontBack?.front,
        greenBackPosition: frontBack?.back,
        snappedToGreenPolygon: green.isPolygon,
      );
    }

    return Map<int, ImportedOsmHole>.unmodifiable(result);
  }

  bool _isCourseRelationOrArea(String? elementType, Map<String, dynamic> tags) {
    final leisure = tags['leisure']?.toString().trim().toLowerCase();
    if (leisure == 'golf_course') return true;
    if (elementType == 'relation') {
      final type = tags['type']?.toString().trim().toLowerCase();
      final route = tags['route']?.toString().trim().toLowerCase();
      final sport = tags['sport']?.toString().trim().toLowerCase();
      if (type == 'golf' || route == 'golf') return true;
      if (type == 'sport' && (sport == null || sport == 'golf')) return true;
    }
    return false;
  }

  List<String> _extractCourseNamesFromTags(Map<String, dynamic> tags) {
    const keys = <String>[
      'name',
      'official_name',
      'alt_name',
      'short_name',
      'golf:course:name',
    ];
    final names = <String>[];
    for (final key in keys) {
      final val = tags[key]?.toString().trim();
      if (val != null && val.isNotEmpty) {
        names.add(val);
      }
    }
    return names;
  }

  List<String> _extractHoleInlineCourseNames(Map<String, dynamic> tags) {
    final names = <String>[];
    for (final key in const <String>['golf:course:name', 'course', 'is_in']) {
      final val = tags[key]?.toString().trim();
      if (val != null && val.isNotEmpty) {
        names.add(val);
      }
    }
    final holeName = tags['name']?.toString().trim();
    if (holeName != null &&
        holeName.isNotEmpty &&
        !RegExp(r'^hole\s*#?\d+$', caseSensitive: false).hasMatch(holeName)) {
      names.add(holeName);
    }
    return names;
  }

  List<String> _collectCandidateCourseNames({
    required _OsmHoleCandidate candidate,
    required Map<int, List<String>> wayIdToCourseNames,
    required List<_OsmCourseArea> courseAreas,
  }) {
    final names = <String>[...candidate.inlineCourseNames];
    if (candidate.wayId != null) {
      final relationNames = wayIdToCourseNames[candidate.wayId!];
      if (relationNames != null) {
        names.addAll(relationNames);
      }
    }
    for (final area in courseAreas) {
      if (isPointInPolygon(candidate.midpoint, area.polygon)) {
        names.addAll(area.names);
      }
    }
    return names;
  }

  double _bestCourseNameScore({
    required String targetCourseName,
    required List<String> candidateNames,
  }) {
    if (targetCourseName.isEmpty || candidateNames.isEmpty) return 0.0;
    var best = double.negativeInfinity;
    for (final candidateName in candidateNames) {
      final score = scoreCourseNameMatch(targetCourseName, candidateName);
      if (score > best) {
        best = score;
      }
    }
    return best.isFinite ? best : 0.0;
  }

  double _scoreCandidateIntrinsic({
    required _OsmHoleCandidate candidate,
    required double nameMatchScore,
    required HoleScorecardExpectation? expected,
  }) {
    var score = 0.0;

    // 1. Course name disambiguation (strongest signal on 36-hole complexes)
    if (nameMatchScore > 0) {
      score += nameMatchScore * 130.0;
    } else if (nameMatchScore < 0) {
      score += nameMatchScore * 120.0;
    }

    // 2. Scorecard par & yardage matching
    if (expected != null) {
      final expectedPar = expected.par;
      if (expectedPar != null) {
        if (candidate.par != null) {
          if (candidate.par == expectedPar) {
            score += 85.0;
          } else {
            score -= 95.0 * (candidate.par! - expectedPar).abs();
          }
        } else {
          // Infer rough par compatibility from measured hole yardage.
          if (expectedPar == 3 && candidate.measuredYards > 290) {
            score -= 75.0;
          } else if (expectedPar == 5 && candidate.measuredYards < 380) {
            score -= 75.0;
          } else if (expectedPar == 4 &&
              (candidate.measuredYards < 220 ||
                  candidate.measuredYards > 550)) {
            score -= 45.0;
          }
        }
      }

      final expectedYards = expected.yards;
      if (expectedYards != null && expectedYards > 0) {
        final diff = (candidate.measuredYards - expectedYards).abs();
        final pct = diff / expectedYards;
        score += 65.0 * (1.0 - (pct / 0.45).clamp(0.0, 1.0));
        if (diff > 75) {
          score -= (diff - 75) * 0.45;
        }
      }
    }

    // 3. Gentle center proximity tie-breaker
    score -= (candidate.distanceToCourseCenterMeters / 1000.0) * 8.0;

    return score;
  }

  double _computeSpatialContinuityBonus({
    required _OsmHoleCandidate candidate,
    required Map<int, _OsmHoleCandidate> anchors,
  }) {
    if (anchors.isEmpty) return 0.0;

    var bonus = 0.0;

    // Previous hole green -> this hole tee (golfers walk directly green to next tee)
    final prevHole = anchors[candidate.holeNumber - 1];
    if (prevHole != null) {
      final distMeters = Geolocator.distanceBetween(
        prevHole.rawGreen.latitude,
        prevHole.rawGreen.longitude,
        candidate.rawTee.latitude,
        candidate.rawTee.longitude,
      );
      bonus += _proximityBonus(distMeters, maxBonus: 48.0, falloffMeters: 700);
    }

    // This hole green -> next hole tee
    final nextHole = anchors[candidate.holeNumber + 1];
    if (nextHole != null) {
      final distMeters = Geolocator.distanceBetween(
        candidate.rawGreen.latitude,
        candidate.rawGreen.longitude,
        nextHole.rawTee.latitude,
        nextHole.rawTee.longitude,
      );
      bonus += _proximityBonus(distMeters, maxBonus: 42.0, falloffMeters: 700);
    }

    // Cluster cohesion against centroid of all already-matched holes
    var sumLat = 0.0;
    var sumLng = 0.0;
    for (final anchor in anchors.values) {
      sumLat += anchor.midpoint.latitude;
      sumLng += anchor.midpoint.longitude;
    }
    final clusterLat = sumLat / anchors.length;
    final clusterLng = sumLng / anchors.length;
    final clusterDist = Geolocator.distanceBetween(
      clusterLat,
      clusterLng,
      candidate.midpoint.latitude,
      candidate.midpoint.longitude,
    );
    bonus += _proximityBonus(clusterDist, maxBonus: 20.0, falloffMeters: 1200);

    return bonus;
  }

  double _proximityBonus(
    double distMeters, {
    required double maxBonus,
    required double falloffMeters,
  }) {
    if (distMeters >= falloffMeters) return 0.0;
    return maxBonus * (1.0 - (distMeters / falloffMeters));
  }

  String _buildCacheKey({
    required double latitude,
    required double longitude,
    required int radiusMeters,
    String? courseName,
    Map<int, HoleScorecardExpectation>? holeExpectations,
  }) {
    final normCourse = normalizeCourseNameTokens(courseName ?? '').join('_');
    final expectSig = holeExpectations == null || holeExpectations.isEmpty
        ? ''
        : (holeExpectations.keys.toList()..sort())
              .map((h) {
                final e = holeExpectations[h]!;
                return '$h:${e.par ?? ''}:${e.yards ?? ''}';
              })
              .join(',');
    return '${latitude.toStringAsFixed(3)},${longitude.toStringAsFixed(3)}:$radiusMeters:$normCourse:$expectSig';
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

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}

final osmHoleImportServiceProvider = Provider<OsmHoleImportService>((ref) {
  return OsmHoleImportService();
});
