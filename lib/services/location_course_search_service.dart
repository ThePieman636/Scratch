import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/course.dart';
import 'course_api_service.dart';

const double metersPerMile = 1609.344;
const String nominatimSearchUrl = 'https://nominatim.openstreetmap.org/search';
const String overpassInterpreterUrl = 'https://overpass-api.de/api/interpreter';
const String osmUserAgent =
    'ScratchGolfApp/1.0 (https://github.com/ThePieman636/Scratch)';

enum SearchRadiusOption {
  miles15(15, '15 mi'),
  miles30(30, '30 mi'),
  miles50(50, '50 mi'),
  statewide(null, 'Statewide');

  final int? miles;
  final String label;

  const SearchRadiusOption(this.miles, this.label);
}

enum LocationCourseSearchErrorType {
  emptyQuery,
  locationNotFound,
  rateLimited,
  network,
  server,
  invalidResponse,
}

class LocationCourseSearchException implements Exception {
  final String message;
  final LocationCourseSearchErrorType type;
  final int? statusCode;

  const LocationCourseSearchException(
    this.message, {
    required this.type,
    this.statusCode,
  });

  @override
  String toString() => 'LocationCourseSearchException($type): $message';
}

class GeocodedLocation {
  final String displayName;
  final double latitude;
  final double longitude;
  final double? southLat;
  final double? northLat;
  final double? westLng;
  final double? eastLng;
  final String? stateName;
  final String? stateCode;
  final String? osmType;
  final int? osmId;
  final bool isState;

  const GeocodedLocation({
    required this.displayName,
    required this.latitude,
    required this.longitude,
    this.southLat,
    this.northLat,
    this.westLng,
    this.eastLng,
    this.stateName,
    this.stateCode,
    this.osmType,
    this.osmId,
    this.isState = false,
  });

  bool get hasBoundingBox =>
      southLat != null &&
      northLat != null &&
      westLng != null &&
      eastLng != null;

  factory GeocodedLocation.fromNominatimJson(
    Map<String, dynamic> json, {
    String? rawQuery,
  }) {
    final lat = double.tryParse(json['lat']?.toString() ?? '');
    final lon = double.tryParse(json['lon']?.toString() ?? '');
    if (lat == null || lon == null) {
      throw const FormatException('Missing lat/lon in Nominatim result.');
    }

    double? south;
    double? north;
    double? west;
    double? east;
    final rawBox = json['boundingbox'];
    if (rawBox is List && rawBox.length == 4) {
      south = double.tryParse(rawBox[0].toString());
      north = double.tryParse(rawBox[1].toString());
      west = double.tryParse(rawBox[2].toString());
      east = double.tryParse(rawBox[3].toString());
    }

    final address = json['address'] is Map
        ? Map<String, dynamic>.from(json['address'] as Map)
        : const <String, dynamic>{};

    final rawStateName = address['state']?.toString().trim();
    String? stateCode;
    final isoLvl4 = address['ISO3166-2-lvl4']?.toString().trim();
    if (isoLvl4 != null && isoLvl4.toUpperCase().startsWith('US-')) {
      stateCode = isoLvl4.substring(3).toUpperCase();
    }

    final matchedFromQuery = rawQuery != null
        ? matchUsStateQuery(rawQuery)
        : null;
    final matchedFromAddress = rawStateName != null
        ? matchUsStateQuery(rawStateName)
        : null;

    final resolvedStateCode =
        stateCode ?? matchedFromAddress?.code ?? matchedFromQuery?.code;
    final resolvedStateName = (rawStateName != null && rawStateName.isNotEmpty)
        ? rawStateName
        : matchedFromAddress?.name ?? matchedFromQuery?.name;

    final addressType = json['addresstype']?.toString().toLowerCase();
    final isState = addressType == 'state' || matchedFromQuery != null;

    return GeocodedLocation(
      displayName: (json['display_name']?.toString() ?? '').trim(),
      latitude: lat,
      longitude: lon,
      southLat: south,
      northLat: north,
      westLng: west,
      eastLng: east,
      stateName: resolvedStateName,
      stateCode: resolvedStateCode,
      osmType: json['osm_type']?.toString().toLowerCase(),
      osmId: int.tryParse(json['osm_id']?.toString() ?? ''),
      isState: isState,
    );
  }
}

class NearbyGolfCourse {
  final String osmId;
  final String name;
  final String? city;
  final String? state;
  final double latitude;
  final double longitude;
  final double? distanceMiles;

  const NearbyGolfCourse({
    required this.osmId,
    required this.name,
    this.city,
    this.state,
    required this.latitude,
    required this.longitude,
    this.distanceMiles,
  });

  String? get locationLabel {
    final parts = <String>[
      if (city != null && city!.trim().isNotEmpty) city!.trim(),
      if (state != null && state!.trim().isNotEmpty) state!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  String? get formattedDistance {
    final miles = distanceMiles;
    if (miles == null) return null;
    if (miles < 10) {
      return '${miles.toStringAsFixed(1)} mi';
    }
    return '${miles.round()} mi';
  }

  /// Creates a fallback [Course] backed by OpenStreetMap metadata and lat/lng
  /// when official scorecard data is unavailable from [CourseApiService].
  Course toFallbackCourse() {
    return Course(
      id: 'osm-$osmId',
      clubName: name,
      courseName: name,
      location: CourseLocation(
        city: city,
        state: state,
        country: 'US',
        latitude: latitude,
        longitude: longitude,
      ),
      maleTees: const [],
      femaleTees: const [],
    );
  }
}

class LocationCourseSearchResult {
  final GeocodedLocation? resolvedLocation;
  final List<NearbyGolfCourse> courses;
  final bool isStatewide;
  final bool fromCache;

  const LocationCourseSearchResult({
    this.resolvedLocation,
    required this.courses,
    this.isStatewide = false,
    this.fromCache = false,
  });

  LocationCourseSearchResult copyWith({bool? fromCache}) {
    return LocationCourseSearchResult(
      resolvedLocation: resolvedLocation,
      courses: courses,
      isStatewide: isStatewide,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

class HydratedCourseResult {
  final Course course;
  final bool hasOfficialTees;
  final String? fallbackNotice;

  const HydratedCourseResult({
    required this.course,
    required this.hasOfficialTees,
    this.fallbackNotice,
  });
}

enum UnifiedCourseSearchSource { courseApi, location }

class UnifiedCourseSearchResult {
  final UnifiedCourseSearchSource source;
  final List<CourseSummary> apiCourses;
  final LocationCourseSearchResult? locationResult;
  final bool fellBackToLocation;
  final bool isDirectNameLookup;
  final bool courseApiUnavailable;
  final String? fallbackNotice;

  const UnifiedCourseSearchResult({
    required this.source,
    this.apiCourses = const [],
    this.locationResult,
    this.fellBackToLocation = false,
    this.isDirectNameLookup = false,
    this.courseApiUnavailable = false,
    this.fallbackNotice,
  });
}

class UsStateMatch {
  final String code;
  final String name;

  const UsStateMatch({required this.code, required this.name});
}

const Map<String, String> _usStatesByCode = {
  'AL': 'Alabama',
  'AK': 'Alaska',
  'AZ': 'Arizona',
  'AR': 'Arkansas',
  'CA': 'California',
  'CO': 'Colorado',
  'CT': 'Connecticut',
  'DE': 'Delaware',
  'DC': 'District of Columbia',
  'FL': 'Florida',
  'GA': 'Georgia',
  'HI': 'Hawaii',
  'ID': 'Idaho',
  'IL': 'Illinois',
  'IN': 'Indiana',
  'IA': 'Iowa',
  'KS': 'Kansas',
  'KY': 'Kentucky',
  'LA': 'Louisiana',
  'ME': 'Maine',
  'MD': 'Maryland',
  'MA': 'Massachusetts',
  'MI': 'Michigan',
  'MN': 'Minnesota',
  'MS': 'Mississippi',
  'MO': 'Missouri',
  'MT': 'Montana',
  'NE': 'Nebraska',
  'NV': 'Nevada',
  'NH': 'New Hampshire',
  'NJ': 'New Jersey',
  'NM': 'New Mexico',
  'NY': 'New York',
  'NC': 'North Carolina',
  'ND': 'North Dakota',
  'OH': 'Ohio',
  'OK': 'Oklahoma',
  'OR': 'Oregon',
  'PA': 'Pennsylvania',
  'RI': 'Rhode Island',
  'SC': 'South Carolina',
  'SD': 'South Dakota',
  'TN': 'Tennessee',
  'TX': 'Texas',
  'UT': 'Utah',
  'VT': 'Vermont',
  'VA': 'Virginia',
  'WA': 'Washington',
  'WV': 'West Virginia',
  'WI': 'Wisconsin',
  'WY': 'Wyoming',
};

/// Returns a [UsStateMatch] if [input] is a US state name or 2-letter postal
/// abbreviation (e.g., `"Missouri"` or `"MO"`), otherwise `null`.
UsStateMatch? matchUsStateQuery(String input) {
  final normalized = input.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return null;

  final upper = normalized.toUpperCase();
  final byCode = _usStatesByCode[upper];
  if (byCode != null) {
    return UsStateMatch(code: upper, name: byCode);
  }

  final lower = normalized.toLowerCase();
  for (final entry in _usStatesByCode.entries) {
    if (entry.value.toLowerCase() == lower) {
      return UsStateMatch(code: entry.key, name: entry.value);
    }
  }
  return null;
}

final RegExp _usZipCodeRegex = RegExp(r'^\d{5}(?:-\d{4})?$');
final RegExp _trailingZipRegex = RegExp(r'\s+\d{5}(?:-\d{4})?$');
final RegExp _hasLetterRegex = RegExp(r'[A-Za-z]');
const Set<String> _usCountryTokens = {
  'us',
  'usa',
  'united states',
  'united states of america',
};

/// Returns `true` when [query] strongly resembles a US geographic location
/// rather than a golf course name:
/// - 5-digit or ZIP+4 US postal codes (e.g., `"65804"`, `"65804-1234"`)
/// - Full US state names or 2-letter postal abbreviations (e.g., `"Missouri"`, `"MO"`)
/// - `City, ST` / `City, State` / `City, ST ZIP` formats (e.g., `"Springfield, MO"`,
///   `"Dallas, Texas"`, `"Springfield, MO 65804"`)
///
/// Unqualified terms such as `"Pinehurst"` or bare city names like
/// `"Springfield"` return `false` so course-name lookup runs first with
/// automatic fallback to location search when zero course matches are found.
bool isLikelyLocationQuery(String query) {
  final normalized = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return false;

  if (_usZipCodeRegex.hasMatch(normalized)) {
    return true;
  }

  if (matchUsStateQuery(normalized) != null) {
    return true;
  }

  if (!normalized.contains(',')) {
    return false;
  }

  final parts = normalized
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.length < 2) return false;

  if (parts.length >= 3 &&
      _usCountryTokens.contains(parts.last.toLowerCase())) {
    parts.removeLast();
  }

  if (!_hasLetterRegex.hasMatch(parts.first)) {
    return false;
  }

  final regionPart = parts.last;
  if (_usZipCodeRegex.hasMatch(regionPart)) {
    return true;
  }

  final regionWithoutZip = regionPart
      .replaceFirst(_trailingZipRegex, '')
      .trim();
  return matchUsStateQuery(regionWithoutZip) != null;
}

class LocationCourseSearchService {
  final http.Client _client;
  final String nominatimUrl;
  final String overpassUrl;
  final Duration timeout;

  final Map<String, GeocodedLocation> _geocodeCache = {};
  final Map<String, LocationCourseSearchResult> _searchCache = {};
  final Map<String, List<NearbyGolfCourse>> _nameSearchCache = {};

  LocationCourseSearchService({
    http.Client? client,
    this.nominatimUrl = nominatimSearchUrl,
    this.overpassUrl = overpassInterpreterUrl,
    this.timeout = const Duration(seconds: 25),
  }) : _client = client ?? http.Client();

  void clearCache() {
    _geocodeCache.clear();
    _searchCache.clear();
    _nameSearchCache.clear();
  }

  Map<String, String> _osmHeaders() {
    return <String, String>{
      'Accept': 'application/json',
      if (!kIsWeb) 'User-Agent': osmUserAgent,
    };
  }

  Future<List<Map<String, dynamic>>> _queryNominatim({
    required String query,
    required int limit,
  }) async {
    final uri = Uri.parse(nominatimUrl).replace(
      queryParameters: {
        'format': 'json',
        'countrycodes': 'us',
        'addressdetails': '1',
        'limit': '$limit',
        'q': query,
      },
    );

    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: _osmHeaders())
          .timeout(timeout);
    } on TimeoutException {
      throw const LocationCourseSearchException(
        'Location lookup timed out. Check your connection and try again.',
        type: LocationCourseSearchErrorType.network,
      );
    } on SocketException {
      throw const LocationCourseSearchException(
        'Unable to reach OpenStreetMap. Check your internet connection.',
        type: LocationCourseSearchErrorType.network,
      );
    } on http.ClientException {
      throw const LocationCourseSearchException(
        'Network error while resolving location. Check your connection.',
        type: LocationCourseSearchErrorType.network,
      );
    }

    if (response.statusCode == 429) {
      throw const LocationCourseSearchException(
        'Location search is temporarily rate-limited. Please wait a moment and try again.',
        type: LocationCourseSearchErrorType.rateLimited,
        statusCode: 429,
      );
    }
    if (response.statusCode != 200) {
      throw LocationCourseSearchException(
        'Location service error (HTTP ${response.statusCode}). Please try again.',
        type: LocationCourseSearchErrorType.server,
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw const FormatException('Expected JSON array from Nominatim.');
      }
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } on FormatException {
      throw const LocationCourseSearchException(
        'Received an unexpected response from OpenStreetMap.',
        type: LocationCourseSearchErrorType.invalidResponse,
      );
    }
  }

  /// Resolves a US city, state, or ZIP code query via OpenStreetMap Nominatim.
  Future<GeocodedLocation> geocodeUsLocation(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      throw const LocationCourseSearchException(
        'Enter a US city, state, or ZIP code to search.',
        type: LocationCourseSearchErrorType.emptyQuery,
      );
    }

    final cacheKey = trimmed.toLowerCase();
    final cached = _geocodeCache[cacheKey];
    if (cached != null) return cached;

    final items = await _queryNominatim(query: trimmed, limit: 1);
    if (items.isEmpty) {
      throw LocationCourseSearchException(
        'Could not find "$trimmed" in the US. Try a city & state or ZIP code.',
        type: LocationCourseSearchErrorType.locationNotFound,
      );
    }

    try {
      final location = GeocodedLocation.fromNominatimJson(
        items.first,
        rawQuery: trimmed,
      );
      _geocodeCache[cacheKey] = location;
      return location;
    } on FormatException {
      throw const LocationCourseSearchException(
        'Received an unexpected response from OpenStreetMap.',
        type: LocationCourseSearchErrorType.invalidResponse,
      );
    }
  }

  /// Searches OpenStreetMap Overpass for named golf courses around GPS
  /// coordinates within [radiusMiles], sorted nearest-first.
  Future<LocationCourseSearchResult> searchNearCoordinates({
    required double latitude,
    required double longitude,
    int radiusMiles = 15,
    GeocodedLocation? resolvedLocation,
  }) async {
    final cacheKey =
        'coord:${latitude.toStringAsFixed(3)},${longitude.toStringAsFixed(3)}:$radiusMiles';
    final cached = _searchCache[cacheKey];
    if (cached != null) {
      return LocationCourseSearchResult(
        resolvedLocation: resolvedLocation ?? cached.resolvedLocation,
        courses: cached.courses,
        isStatewide: false,
        fromCache: true,
      );
    }

    final radiusMeters = (radiusMiles * metersPerMile).round();
    final overpassQuery =
        '''
[out:json][timeout:25];
(
  node["leisure"="golf_course"]["name"](around:$radiusMeters,$latitude,$longitude);
  way["leisure"="golf_course"]["name"](around:$radiusMeters,$latitude,$longitude);
  relation["leisure"="golf_course"]["name"](around:$radiusMeters,$latitude,$longitude);
);
out center tags;
''';

    final courses = await _executeOverpassQuery(
      overpassQuery: overpassQuery,
      referenceLat: latitude,
      referenceLng: longitude,
      fallbackState: resolvedLocation?.stateCode ?? resolvedLocation?.stateName,
    );

    final result = LocationCourseSearchResult(
      resolvedLocation: resolvedLocation,
      courses: courses,
      isStatewide: false,
      fromCache: false,
    );
    _searchCache[cacheKey] = result;
    return result;
  }

  /// Searches OpenStreetMap for golf courses matching a US city, state, or ZIP
  /// code [query] with the chosen [radius].
  Future<LocationCourseSearchResult> searchByLocationQuery({
    required String query,
    required SearchRadiusOption radius,
  }) async {
    final location = await geocodeUsLocation(query);

    final useStatewide = radius == SearchRadiusOption.statewide;
    if (useStatewide &&
        (location.stateCode != null ||
            (location.osmType == 'relation' && location.osmId != null) ||
            location.hasBoundingBox)) {
      return _searchStatewide(location);
    }

    return searchNearCoordinates(
      latitude: location.latitude,
      longitude: location.longitude,
      radiusMiles: radius.miles ?? 30,
      resolvedLocation: location,
    );
  }

  static final RegExp _hasGolfKeywordRegex = RegExp(
    r'\b(golf|country club|links)\b',
    caseSensitive: false,
  );
  static final RegExp _golfPoiNameRegex = RegExp(
    r'\b(golf|country club|golf club|golf course|golf links|driving range)\b',
    caseSensitive: false,
  );
  static const Set<String> _nonGolfOsmClasses = {
    'highway',
    'boundary',
    'place',
    'waterway',
    'railway',
    'natural',
  };

  /// Searches OpenStreetMap Nominatim directly for US golf course POIs by name
  /// (e.g., `"betty allison"` -> `"Betty Allison Golf Course"`), prioritizing
  /// `leisure=golf_course` and golf-named results without running an expensive
  /// statewide Overpass scan.
  Future<List<NearbyGolfCourse>> searchCoursesByName(
    String query, {
    LatLng? nearLocation,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final nearKey = nearLocation != null
        ? '${nearLocation.latitude.toStringAsFixed(2)},${nearLocation.longitude.toStringAsFixed(2)}'
        : 'us';
    final cacheKey = 'name:${trimmed.toLowerCase()}:$nearKey';
    final cached = _nameSearchCache[cacheKey];
    if (cached != null) return cached;

    final alreadyMentionsGolf = _hasGolfKeywordRegex.hasMatch(trimmed);
    final candidateQueries = alreadyMentionsGolf
        ? <String>[trimmed]
        : <String>['$trimmed golf', trimmed];

    final scoredMatches =
        <({NearbyGolfCourse course, int priority, int order})>[];
    var orderIndex = 0;

    for (final candidateQuery in candidateQueries) {
      final items = await _queryNominatim(query: candidateQuery, limit: 10);

      // If this was the raw query and Nominatim returned a valid US location,
      // warm the geocode cache so a subsequent bare-city Overpass fallback
      // does not repeat the same Nominatim request.
      if (candidateQuery == trimmed && items.isNotEmpty) {
        final geoKey = trimmed.toLowerCase();
        if (!_geocodeCache.containsKey(geoKey)) {
          try {
            _geocodeCache[geoKey] = GeocodedLocation.fromNominatimJson(
              items.first,
              rawQuery: trimmed,
            );
          } on FormatException {
            // Ignore malformed location entry.
          }
        }
      }

      for (final item in items) {
        final match = _parseNominatimGolfPoi(item, nearLocation: nearLocation);
        if (match != null) {
          scoredMatches.add((
            course: match.course,
            priority: match.priority,
            order: orderIndex++,
          ));
        }
      }

      if (scoredMatches.isNotEmpty) {
        break;
      }
    }

    scoredMatches.sort((a, b) {
      final priorityCompare = b.priority.compareTo(a.priority);
      if (priorityCompare != 0) return priorityCompare;
      if (nearLocation != null &&
          a.course.distanceMiles != null &&
          b.course.distanceMiles != null) {
        final distCompare = a.course.distanceMiles!.compareTo(
          b.course.distanceMiles!,
        );
        if (distCompare != 0) return distCompare;
      }
      return a.order.compareTo(b.order);
    });

    final deduplicated = <NearbyGolfCourse>[];
    for (final entry in scoredMatches) {
      final course = entry.course;
      final normalizedName = course.name.toLowerCase();
      final duplicateIndex = deduplicated.indexWhere((existing) {
        if (existing.name.toLowerCase() != normalizedName) return false;
        final separationMeters = Geolocator.distanceBetween(
          existing.latitude,
          existing.longitude,
          course.latitude,
          course.longitude,
        );
        return separationMeters < metersPerMile;
      });
      if (duplicateIndex == -1) {
        deduplicated.add(course);
      } else if (deduplicated[duplicateIndex].city == null &&
          course.city != null) {
        deduplicated[duplicateIndex] = course;
      }
    }

    final result = List<NearbyGolfCourse>.unmodifiable(deduplicated);
    _nameSearchCache[cacheKey] = result;
    return result;
  }

  ({NearbyGolfCourse course, int priority})? _parseNominatimGolfPoi(
    Map<String, dynamic> item, {
    LatLng? nearLocation,
  }) {
    final lat = double.tryParse(item['lat']?.toString() ?? '');
    final lon = double.tryParse(item['lon']?.toString() ?? '');
    if (lat == null || lon == null) return null;

    final osmClass = (item['class'] ?? item['category'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final osmType = (item['type'] ?? '').toString().trim().toLowerCase();
    final addressType = (item['addresstype'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    final displayName = (item['display_name']?.toString() ?? '').trim();
    final rawName = (item['name']?.toString() ?? '').trim();
    final fallbackFirstSegment = displayName.isNotEmpty
        ? displayName.split(',').first.trim()
        : '';
    final name = rawName.isNotEmpty ? rawName : fallbackFirstSegment;
    if (name.isEmpty) return null;

    final isExplicitGolfCourse =
        (osmClass == 'leisure' && osmType == 'golf_course') ||
        osmType == 'golf_course' ||
        addressType == 'golf_course';

    int priority = 0;
    if (isExplicitGolfCourse) {
      priority = 100;
    } else if (!_nonGolfOsmClasses.contains(osmClass) &&
        _golfPoiNameRegex.hasMatch(name)) {
      priority = 60;
    } else {
      return null;
    }

    final address = item['address'] is Map
        ? Map<String, dynamic>.from(item['address'] as Map)
        : const <String, dynamic>{};

    final city = _firstNonEmptyString([
      address['city'],
      address['town'],
      address['village'],
      address['municipality'],
      address['hamlet'],
    ]);

    String? state;
    final isoLvl4 = address['ISO3166-2-lvl4']?.toString().trim();
    if (isoLvl4 != null && isoLvl4.toUpperCase().startsWith('US-')) {
      state = isoLvl4.substring(3).toUpperCase();
    } else {
      final rawState = address['state']?.toString().trim();
      if (rawState != null && rawState.isNotEmpty) {
        state = matchUsStateQuery(rawState)?.code ?? rawState;
      }
    }

    final rawOsmType = (item['osm_type']?.toString() ?? 'poi').toLowerCase();
    final rawOsmId = item['osm_id']?.toString() ?? '${name.hashCode}';
    final distanceMiles = nearLocation != null
        ? Geolocator.distanceBetween(
                nearLocation.latitude,
                nearLocation.longitude,
                lat,
                lon,
              ) /
              metersPerMile
        : null;

    return (
      course: NearbyGolfCourse(
        osmId: '$rawOsmType/$rawOsmId',
        name: name,
        city: city,
        state: state,
        latitude: lat,
        longitude: lon,
        distanceMiles: distanceMiles,
      ),
      priority: priority,
    );
  }

  String? _firstNonEmptyString(List<Object?> candidates) {
    for (final candidate in candidates) {
      final text = candidate?.toString().trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  /// Smart unified search router:
  /// - Routes US ZIP codes, `City, ST` / `City, State` queries, and US states
  ///   directly to [searchByLocationQuery] (skipping [CourseApiService]).
  /// - Queries [CourseApiService.searchCourses] first for course names and
  ///   unqualified terms; if it returns zero results OR fails (timeout, network
  ///   error, 429 rate limit, or 5xx error), automatically falls back to
  ///   OpenStreetMap [searchCoursesByName], and if no direct golf POI matches
  ///   exist, falls back to [searchByLocationQuery] (so bare city names like
  ///   `"Springfield"` still work).
  /// - Only surfaces an error if both [CourseApiService] and OpenStreetMap fail.
  Future<UnifiedCourseSearchResult> searchUnified({
    required String query,
    required SearchRadiusOption radius,
    required CourseApiService courseApiService,
    LatLng? nearLocation,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      throw const LocationCourseSearchException(
        'Enter a course name, city, state, or ZIP code, or tap Near Me.',
        type: LocationCourseSearchErrorType.emptyQuery,
      );
    }

    if (isLikelyLocationQuery(trimmed)) {
      final locationResult = await searchByLocationQuery(
        query: trimmed,
        radius: radius,
      );
      return UnifiedCourseSearchResult(
        source: UnifiedCourseSearchSource.location,
        locationResult: locationResult,
      );
    }

    var courseApiFailed = false;
    List<CourseSummary> apiCourses = const [];
    try {
      apiCourses = await courseApiService.searchCourses(trimmed);
    } on CourseApiException {
      courseApiFailed = true;
    } on TimeoutException {
      courseApiFailed = true;
    } on SocketException {
      courseApiFailed = true;
    } on http.ClientException {
      courseApiFailed = true;
    }

    if (apiCourses.isNotEmpty) {
      return UnifiedCourseSearchResult(
        source: UnifiedCourseSearchSource.courseApi,
        apiCourses: apiCourses,
      );
    }

    final fallbackNotice = courseApiFailed
        ? 'Showing map search results'
        : null;

    // Step 1: Try direct Nominatim golf-course POI lookup by name first.
    final directMatches = await searchCoursesByName(
      trimmed,
      nearLocation: nearLocation,
    );
    if (directMatches.isNotEmpty) {
      return UnifiedCourseSearchResult(
        source: UnifiedCourseSearchSource.location,
        locationResult: LocationCourseSearchResult(courses: directMatches),
        fellBackToLocation: true,
        isDirectNameLookup: true,
        courseApiUnavailable: courseApiFailed,
        fallbackNotice: fallbackNotice,
      );
    }

    // Step 2: No direct golf POI found — fall back to location/radius Overpass
    // search so bare city names (e.g., "Springfield") still discover courses.
    try {
      final locationResult = await searchByLocationQuery(
        query: trimmed,
        radius: radius,
      );
      return UnifiedCourseSearchResult(
        source: UnifiedCourseSearchSource.location,
        locationResult: locationResult,
        fellBackToLocation: true,
        isDirectNameLookup: false,
        courseApiUnavailable: courseApiFailed,
        fallbackNotice: fallbackNotice,
      );
    } on LocationCourseSearchException catch (error) {
      if (error.type == LocationCourseSearchErrorType.locationNotFound) {
        return UnifiedCourseSearchResult(
          source: UnifiedCourseSearchSource.courseApi,
          apiCourses: const [],
          courseApiUnavailable: courseApiFailed,
          fallbackNotice: fallbackNotice,
        );
      }
      rethrow;
    }
  }

  Future<LocationCourseSearchResult> _searchStatewide(
    GeocodedLocation location,
  ) async {
    final stateKey =
        (location.stateCode ??
                location.stateName ??
                location.displayName.toLowerCase())
            .toLowerCase();
    final cacheKey = 'state:$stateKey';
    final cached = _searchCache[cacheKey];
    if (cached != null) {
      return cached.copyWith(fromCache: true);
    }

    final String overpassQuery;
    if (location.stateCode != null) {
      overpassQuery =
          '''
[out:json][timeout:25];
area["ISO3166-2"="US-${location.stateCode}"]["admin_level"="4"]->.searchArea;
(
  node["leisure"="golf_course"]["name"](area.searchArea);
  way["leisure"="golf_course"]["name"](area.searchArea);
  relation["leisure"="golf_course"]["name"](area.searchArea);
);
out center tags;
''';
    } else if (location.osmType == 'relation' && location.osmId != null) {
      final areaId = 3600000000 + location.osmId!;
      overpassQuery =
          '''
[out:json][timeout:25];
area($areaId)->.searchArea;
(
  node["leisure"="golf_course"]["name"](area.searchArea);
  way["leisure"="golf_course"]["name"](area.searchArea);
  relation["leisure"="golf_course"]["name"](area.searchArea);
);
out center tags;
''';
    } else {
      overpassQuery =
          '''
[out:json][timeout:25];
(
  node["leisure"="golf_course"]["name"](${location.southLat},${location.westLng},${location.northLat},${location.eastLng});
  way["leisure"="golf_course"]["name"](${location.southLat},${location.westLng},${location.northLat},${location.eastLng});
  relation["leisure"="golf_course"]["name"](${location.southLat},${location.westLng},${location.northLat},${location.eastLng});
);
out center tags;
''';
    }

    final courses = await _executeOverpassQuery(
      overpassQuery: overpassQuery,
      referenceLat: location.latitude,
      referenceLng: location.longitude,
      fallbackState: location.stateCode ?? location.stateName,
    );

    final result = LocationCourseSearchResult(
      resolvedLocation: location,
      courses: courses,
      isStatewide: true,
      fromCache: false,
    );
    _searchCache[cacheKey] = result;
    return result;
  }

  Future<List<NearbyGolfCourse>> _executeOverpassQuery({
    required String overpassQuery,
    required double referenceLat,
    required double referenceLng,
    String? fallbackState,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(overpassUrl),
            headers: _osmHeaders(),
            body: {'data': overpassQuery},
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const LocationCourseSearchException(
        'Golf course map search timed out. Try a smaller radius or search by name.',
        type: LocationCourseSearchErrorType.network,
      );
    } on SocketException {
      throw const LocationCourseSearchException(
        'Unable to reach OpenStreetMap Overpass API. Check your internet connection.',
        type: LocationCourseSearchErrorType.network,
      );
    } on http.ClientException {
      throw const LocationCourseSearchException(
        'Network error while fetching nearby golf courses.',
        type: LocationCourseSearchErrorType.network,
      );
    }

    if (response.statusCode == 429) {
      throw const LocationCourseSearchException(
        'OpenStreetMap search is busy right now. Please try again in a few seconds.',
        type: LocationCourseSearchErrorType.rateLimited,
        statusCode: 429,
      );
    }
    if (response.statusCode != 200) {
      throw LocationCourseSearchException(
        'Nearby course lookup failed (HTTP ${response.statusCode}). Please try again.',
        type: LocationCourseSearchErrorType.server,
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object from Overpass.');
      }
      final elements = decoded['elements'];
      if (elements is! List) return const [];

      return parseOverpassGolfCourses(
        elements,
        referenceLat: referenceLat,
        referenceLng: referenceLng,
        fallbackState: fallbackState,
      );
    } on FormatException {
      throw const LocationCourseSearchException(
        'Received an unexpected response while searching nearby courses.',
        type: LocationCourseSearchErrorType.invalidResponse,
      );
    }
  }

  /// Parses Overpass `elements` into deduplicated [NearbyGolfCourse] items
  /// sorted nearest-first by distance from ([referenceLat], [referenceLng]).
  List<NearbyGolfCourse> parseOverpassGolfCourses(
    List<dynamic> elements, {
    required double referenceLat,
    required double referenceLng,
    String? fallbackState,
  }) {
    final parsed = <NearbyGolfCourse>[];

    for (final raw in elements) {
      if (raw is! Map) continue;
      final element = Map<String, dynamic>.from(raw);
      final tags = element['tags'] is Map
          ? Map<String, dynamic>.from(element['tags'] as Map)
          : const <String, dynamic>{};

      final name = tags['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;

      double? lat = (element['lat'] as num?)?.toDouble();
      double? lng = (element['lon'] as num?)?.toDouble();
      if ((lat == null || lng == null) && element['center'] is Map) {
        final center = Map<String, dynamic>.from(element['center'] as Map);
        lat = (center['lat'] as num?)?.toDouble();
        lng = (center['lon'] as num?)?.toDouble();
      }
      if (lat == null || lng == null) continue;

      final type = element['type']?.toString() ?? 'node';
      final id = element['id']?.toString() ?? '$lat,$lng';
      final city = (tags['addr:city'] ?? tags['is_in:city'])?.toString().trim();
      final state =
          (tags['addr:state'] ?? tags['is_in:state'])?.toString().trim() ??
          fallbackState;

      final meters = Geolocator.distanceBetween(
        referenceLat,
        referenceLng,
        lat,
        lng,
      );
      final distanceMiles = meters / metersPerMile;

      parsed.add(
        NearbyGolfCourse(
          osmId: '$type/$id',
          name: name,
          city: (city != null && city.isNotEmpty) ? city : null,
          state: (state != null && state.isNotEmpty) ? state : null,
          latitude: lat,
          longitude: lng,
          distanceMiles: distanceMiles,
        ),
      );
    }

    parsed.sort((a, b) {
      final distCompare = (a.distanceMiles ?? double.infinity).compareTo(
        b.distanceMiles ?? double.infinity,
      );
      if (distCompare != 0) return distCompare;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    // Deduplicate overlapping OSM node/way representations of the same course.
    final deduplicated = <NearbyGolfCourse>[];
    for (final course in parsed) {
      final normalizedName = _normalizeCourseName(course.name);
      final duplicateIndex = deduplicated.indexWhere((existing) {
        if (_normalizeCourseName(existing.name) != normalizedName) return false;
        final separationMeters = Geolocator.distanceBetween(
          existing.latitude,
          existing.longitude,
          course.latitude,
          course.longitude,
        );
        return separationMeters < metersPerMile;
      });

      if (duplicateIndex == -1) {
        deduplicated.add(course);
      } else {
        final existing = deduplicated[duplicateIndex];
        if (existing.city == null && course.city != null) {
          deduplicated[duplicateIndex] = course;
        }
      }
    }

    return List<NearbyGolfCourse>.unmodifiable(deduplicated);
  }

  /// Attempts a single course API lookup by course name to attach official tee
  /// boxes and pars to a location-discovered [NearbyGolfCourse].
  ///
  /// When [skipApiLookup] is `true` (for example, right after [CourseApiService]
  /// timed out or errored during search), skips the network call immediately so
  /// selecting a fallback course never hangs again.
  Future<HydratedCourseResult> hydrateNearbyCourse({
    required NearbyGolfCourse nearby,
    required CourseApiService courseApiService,
    bool skipApiLookup = false,
  }) async {
    if (skipApiLookup) {
      return HydratedCourseResult(
        course: nearby.toFallbackCourse(),
        hasOfficialTees: false,
        fallbackNotice:
            'Official scorecard unavailable — standard pars will be used with GPS centered on this course.',
      );
    }

    try {
      final matches = await courseApiService.searchCourses(nearby.name);
      final bestMatch = _pickBestApiMatch(nearby, matches);
      if (bestMatch == null) {
        return HydratedCourseResult(
          course: nearby.toFallbackCourse(),
          hasOfficialTees: false,
          fallbackNotice:
              'Official tee data not found — standard pars will be used with GPS centered on this course.',
        );
      }

      final detailed = await courseApiService.getCourseById(bestMatch.id);
      final mergedLocation = CourseLocation(
        address: detailed.location?.address,
        city: detailed.location?.city ?? nearby.city,
        state: detailed.location?.state ?? nearby.state,
        country: detailed.location?.country ?? 'US',
        latitude: detailed.location?.latitude ?? nearby.latitude,
        longitude: detailed.location?.longitude ?? nearby.longitude,
      );

      final hydrated = Course(
        id: detailed.id,
        clubName: detailed.clubName,
        courseName: detailed.courseName,
        location: mergedLocation,
        maleTees: detailed.maleTees,
        femaleTees: detailed.femaleTees,
      );

      return HydratedCourseResult(
        course: hydrated,
        hasOfficialTees: hydrated.allTees.isNotEmpty,
        fallbackNotice: hydrated.allTees.isEmpty
            ? 'No tee box details listed — standard pars will be used with GPS centered on this course.'
            : null,
      );
    } on CourseApiException catch (error) {
      final notice = error.type == CourseApiErrorType.rateLimited
          ? 'Scorecard lookup is rate-limited — using standard pars with GPS centered on this course.'
          : 'Official scorecard unavailable — using standard pars with GPS centered on this course.';
      return HydratedCourseResult(
        course: nearby.toFallbackCourse(),
        hasOfficialTees: false,
        fallbackNotice: notice,
      );
    } catch (_) {
      return HydratedCourseResult(
        course: nearby.toFallbackCourse(),
        hasOfficialTees: false,
        fallbackNotice:
            'Official scorecard unavailable — using standard pars with GPS centered on this course.',
      );
    }
  }

  CourseSummary? _pickBestApiMatch(
    NearbyGolfCourse nearby,
    List<CourseSummary> candidates,
  ) {
    if (candidates.isEmpty) return null;

    final targetName = _normalizeCourseName(nearby.name);
    if (targetName.isEmpty) return null;
    final targetCity = nearby.city?.trim().toLowerCase();
    final targetState = nearby.state?.trim().toLowerCase();

    CourseSummary? best;
    var bestScore = 0;

    for (final candidate in candidates) {
      final candidateDisplay = _normalizeCourseName(candidate.displayName);
      final candidateCourse = _normalizeCourseName(candidate.courseName);
      final candidateClub = _normalizeCourseName(candidate.clubName);

      var score = 0;
      if (candidateDisplay == targetName ||
          candidateCourse == targetName ||
          candidateClub == targetName) {
        score += 100;
      } else if ((candidateDisplay.isNotEmpty &&
              (candidateDisplay.contains(targetName) ||
                  targetName.contains(candidateDisplay))) ||
          (candidateCourse.isNotEmpty &&
              (candidateCourse.contains(targetName) ||
                  targetName.contains(candidateCourse)))) {
        score += 60;
      }

      if (score == 0) continue;

      final candCity = candidate.location?.city?.trim().toLowerCase();
      final candState = candidate.location?.state?.trim().toLowerCase();
      if (targetCity != null && candCity == targetCity) {
        score += 25;
      }
      if (targetState != null &&
          candState != null &&
          _statesMatch(targetState, candState)) {
        score += 20;
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    return best;
  }

  bool _statesMatch(String a, String b) {
    if (a == b) return true;
    final matchA = matchUsStateQuery(a);
    final matchB = matchUsStateQuery(b);
    return matchA != null && matchB != null && matchA.code == matchB.code;
  }

  String _normalizeCourseName(String name) {
    final cleaned = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final stripped = cleaned
        .replaceAll(
          RegExp(r'\b(golf|course|club|country|links|resort|the)\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped.isNotEmpty ? stripped : cleaned;
  }
}

final locationCourseSearchServiceProvider =
    Provider<LocationCourseSearchService>((ref) {
      return LocationCourseSearchService();
    });
