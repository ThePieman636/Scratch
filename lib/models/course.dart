import 'hole.dart';
import 'round.dart';

class CourseLocation {
  final String? address;
  final String? city;
  final String? state;
  final String? country;
  final double? latitude;
  final double? longitude;

  const CourseLocation({
    this.address,
    this.city,
    this.state,
    this.country,
    this.latitude,
    this.longitude,
  });

  factory CourseLocation.fromJson(Map<String, dynamic> json) {
    return CourseLocation(
      address: json['address'] as String?,
      city: json['city'] as String?,
      state: json['state'] as String?,
      country: json['country'] as String?,
      latitude: ((json['latitude'] ?? json['lat']) as num?)?.toDouble(),
      longitude: ((json['longitude'] ?? json['lng']) as num?)?.toDouble(),
    );
  }

  static CourseLocation? fromCourseJson(Map<String, dynamic> json) {
    final nested = json['location'];
    if (nested is Map) {
      return CourseLocation.fromJson(Map<String, dynamic>.from(nested));
    }
    final hasTopLevelLocation =
        json['city'] != null ||
        json['state'] != null ||
        json['country'] != null ||
        json['address'] != null ||
        json['latitude'] != null ||
        json['lat'] != null ||
        json['longitude'] != null ||
        json['lng'] != null;
    if (!hasTopLevelLocation) return null;
    return CourseLocation.fromJson(json);
  }

  String? get displayLabel {
    final parts = <String>[
      if (city != null && city!.trim().isNotEmpty) city!.trim(),
      if (state != null && state!.trim().isNotEmpty) state!.trim(),
    ];
    if (parts.isNotEmpty) return parts.join(', ');
    if (country != null && country!.trim().isNotEmpty) return country!.trim();
    return null;
  }
}

class CourseHole {
  final int number;
  final int par;
  final int? yardage;
  final int? handicap;

  const CourseHole({
    required this.number,
    required this.par,
    this.yardage,
    this.handicap,
  });

  factory CourseHole.fromJson(
    Map<String, dynamic> json, {
    required int fallbackNumber,
    int? yardageOverride,
  }) {
    final rawNumber = json['hole_number'] ?? json['number'];
    final rawHandicap = json['handicap_index'] ?? json['handicap'];
    return CourseHole(
      number: rawNumber is num ? rawNumber.toInt() : fallbackNumber,
      par: (json['par'] as num).toInt(),
      yardage: yardageOverride ?? (json['yardage'] as num?)?.toInt(),
      handicap: rawHandicap is num ? rawHandicap.toInt() : null,
    );
  }
}

class TeeBox {
  final String teeName;
  final String gender;
  final double? courseRating;
  final int? slopeRating;
  final int? totalYards;
  final int? parTotal;
  final int numberOfHoles;
  final List<CourseHole> holes;

  const TeeBox({
    required this.teeName,
    required this.gender,
    this.courseRating,
    this.slopeRating,
    this.totalYards,
    this.parTotal,
    required this.numberOfHoles,
    required this.holes,
  });

  factory TeeBox.fromJson(
    Map<String, dynamic> json, {
    required String gender,
    List<CourseHole>? sharedHoles,
  }) {
    final rawHoles = json['holes'];
    final List<CourseHole> parsedHoles;
    if (sharedHoles != null) {
      parsedHoles = sharedHoles;
    } else if (rawHoles is List) {
      parsedHoles = List<CourseHole>.generate(rawHoles.length, (index) {
        final holeMap = Map<String, dynamic>.from(rawHoles[index] as Map);
        return CourseHole.fromJson(holeMap, fallbackNumber: index + 1);
      });
    } else {
      parsedHoles = const [];
    }

    final rawSlope = json['slope'] ?? json['slope_rating'];
    final rawTotalYards = json['yardage'] ?? json['total_yards'];
    final rawParTotal = json['par'] ?? json['par_total'];
    final rawHoleCount = json['number_of_holes'];

    return TeeBox(
      teeName: (json['tee_name'] as String?) ?? 'Standard',
      gender: gender,
      courseRating: (json['course_rating'] as num?)?.toDouble(),
      slopeRating: rawSlope is num ? rawSlope.toInt() : null,
      totalYards: rawTotalYards is num ? rawTotalYards.toInt() : null,
      parTotal: rawParTotal is num ? rawParTotal.toInt() : null,
      numberOfHoles: rawHoleCount is num
          ? rawHoleCount.toInt()
          : parsedHoles.length,
      holes: List<CourseHole>.unmodifiable(parsedHoles),
    );
  }

  /// Builds playable [Hole] instances pre-filled with real pars and yardages.
  List<Hole> toRoundHoles(RoundLength length) {
    final desiredCount = length == RoundLength.nine ? 9 : 18;
    final selectedHoles = holes.take(desiredCount).toList();
    return List<Hole>.generate(selectedHoles.length, (index) {
      final h = selectedHoles[index];
      return Hole(
        number: index + 1,
        par: h.par,
        yardage: h.yardage,
        fairwayHit: h.par == 3 ? null : false,
      );
    });
  }
}

class CourseSummary {
  final String id;
  final String clubName;
  final String courseName;
  final CourseLocation? location;

  const CourseSummary({
    required this.id,
    required this.clubName,
    required this.courseName,
    this.location,
  });

  factory CourseSummary.fromJson(Map<String, dynamic> json) {
    return CourseSummary(
      id: json['id'].toString(),
      clubName: (json['club_name'] as String?) ?? '',
      courseName:
          (json['course_name'] as String?) ?? (json['name'] as String?) ?? '',
      location: CourseLocation.fromCourseJson(json),
    );
  }

  String get displayName => _formatCourseDisplayName(clubName, courseName);
}

class Course {
  final String id;
  final String clubName;
  final String courseName;
  final CourseLocation? location;
  final List<TeeBox> maleTees;
  final List<TeeBox> femaleTees;

  const Course({
    required this.id,
    required this.clubName,
    required this.courseName,
    this.location,
    this.maleTees = const [],
    this.femaleTees = const [],
  });

  List<TeeBox> get allTees => [...maleTees, ...femaleTees];

  String get displayName => _formatCourseDisplayName(clubName, courseName);

  factory Course.fromJson(Map<String, dynamic> json) {
    final teesJson = json['tees'];
    final rawHolesData = json['holes_data'] is List
        ? json['holes_data'] as List<dynamic>
        : (json['holes'] is List ? json['holes'] as List<dynamic> : const []);

    final holeMaps =
        rawHolesData
            .whereType<Map>()
            .map((h) => Map<String, dynamic>.from(h))
            .toList()
          ..sort((a, b) {
            final numA = ((a['number'] ?? a['hole_number']) as num?)?.toInt();
            final numB = ((b['number'] ?? b['hole_number']) as num?)?.toInt();
            return (numA ?? 0).compareTo(numB ?? 0);
          });

    final male = <TeeBox>[];
    final female = <TeeBox>[];

    if (teesJson is List) {
      // OpenGolfAPI format: flat list of tees with `gender`, `tee_color`,
      // `tee_name`, `tee_key`, and course-level `holes_data` with per-tee
      // `yardages` maps.
      for (final item in teesJson.whereType<Map>()) {
        final teeMap = Map<String, dynamic>.from(item);
        final rawGender = (teeMap['gender'] as String? ?? 'male')
            .trim()
            .toLowerCase();
        final gender = rawGender.startsWith('f') ? 'female' : 'male';
        final holesForTee = _buildHolesForOpenGolfTee(teeMap, holeMaps);
        final tee = TeeBox.fromJson(
          teeMap,
          gender: gender,
          sharedHoles: holesForTee.isNotEmpty ? holesForTee : null,
        );
        if (gender == 'female') {
          female.add(tee);
        } else {
          male.add(tee);
        }
      }
    } else if (teesJson is Map) {
      // Grouped format: {"male": [...], "female": [...]}
      for (final gender in const ['male', 'female']) {
        final raw = teesJson[gender];
        if (raw is! List) continue;
        for (final item in raw.whereType<Map>()) {
          final tee = TeeBox.fromJson(
            Map<String, dynamic>.from(item),
            gender: gender,
          );
          if (gender == 'female') {
            female.add(tee);
          } else {
            male.add(tee);
          }
        }
      }
    }

    // If OpenGolfAPI returned hole data but no explicit tee rows, expose a
    // Standard tee so players still get real pars.
    if (male.isEmpty && female.isEmpty && holeMaps.isNotEmpty) {
      final standardHoles = List<CourseHole>.generate(holeMaps.length, (index) {
        final map = holeMaps[index];
        return CourseHole.fromJson(map, fallbackNumber: index + 1);
      });
      final totalPar = standardHoles.fold<int>(0, (sum, h) => sum + h.par);
      male.add(
        TeeBox(
          teeName: 'Standard',
          gender: 'male',
          parTotal: (json['par'] as num?)?.toInt() ?? totalPar,
          totalYards: (json['yardage'] as num?)?.toInt(),
          numberOfHoles: standardHoles.length,
          holes: List<CourseHole>.unmodifiable(standardHoles),
        ),
      );
    }

    return Course(
      id: json['id'].toString(),
      clubName: (json['club_name'] as String?) ?? '',
      courseName:
          (json['course_name'] as String?) ?? (json['name'] as String?) ?? '',
      location: CourseLocation.fromCourseJson(json),
      maleTees: List<TeeBox>.unmodifiable(male),
      femaleTees: List<TeeBox>.unmodifiable(female),
    );
  }
}

List<CourseHole> _buildHolesForOpenGolfTee(
  Map<String, dynamic> teeMap,
  List<Map<String, dynamic>> holeMaps,
) {
  if (holeMaps.isEmpty) return const [];

  final candidateKeys = <String>[];
  void addKey(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      candidateKeys.add(raw.trim().toLowerCase());
    }
  }

  addKey(teeMap['tee_color']);
  addKey(teeMap['tee_name']);
  addKey(teeMap['tee_key']);
  final teeKey = teeMap['tee_key'];
  if (teeKey is String && teeKey.contains('-')) {
    addKey(teeKey.split('-').first);
  }

  return List<CourseHole>.generate(holeMaps.length, (index) {
    final holeMap = holeMaps[index];
    int? resolvedYardage;
    final yardagesRaw = holeMap['yardages'];
    if (yardagesRaw is Map) {
      final normalized = <String, int>{};
      for (final entry in yardagesRaw.entries) {
        final value = entry.value;
        if (value is num) {
          normalized[entry.key.toString().trim().toLowerCase()] = value.toInt();
        }
      }
      for (final key in candidateKeys) {
        if (normalized.containsKey(key)) {
          resolvedYardage = normalized[key];
          break;
        }
      }
    }

    return CourseHole.fromJson(
      holeMap,
      fallbackNumber: index + 1,
      yardageOverride: resolvedYardage,
    );
  });
}

String _formatCourseDisplayName(String clubName, String courseName) {
  final club = clubName.trim();
  final course = courseName.trim();
  if (course.isEmpty) return club;
  if (club.isEmpty ||
      course.toLowerCase() == club.toLowerCase() ||
      course.toLowerCase().contains(club.toLowerCase())) {
    return course;
  }
  return '$club - $course';
}
