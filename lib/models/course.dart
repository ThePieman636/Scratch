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
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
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
  }) {
    final rawNumber = json['hole_number'] ?? json['number'];
    return CourseHole(
      number: rawNumber is num ? rawNumber.toInt() : fallbackNumber,
      par: (json['par'] as num).toInt(),
      yardage: (json['yardage'] as num?)?.toInt(),
      handicap: (json['handicap'] as num?)?.toInt(),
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

  factory TeeBox.fromJson(Map<String, dynamic> json, {required String gender}) {
    final rawHoles = (json['holes'] as List<dynamic>? ?? const <dynamic>[]);
    final parsedHoles = List<CourseHole>.generate(rawHoles.length, (index) {
      final holeMap = Map<String, dynamic>.from(rawHoles[index] as Map);
      return CourseHole.fromJson(holeMap, fallbackNumber: index + 1);
    });

    return TeeBox(
      teeName: (json['tee_name'] as String?) ?? 'Standard',
      gender: gender,
      courseRating: (json['course_rating'] as num?)?.toDouble(),
      slopeRating: (json['slope_rating'] as num?)?.toInt(),
      totalYards: (json['total_yards'] as num?)?.toInt(),
      parTotal: (json['par_total'] as num?)?.toInt(),
      numberOfHoles:
          (json['number_of_holes'] as num?)?.toInt() ?? parsedHoles.length,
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
  /// Course ID from GolfCourseAPI (8-char alphanumeric string in v1.4+, also
  /// accepts legacy numeric IDs via `.toString()`).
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
    final locationJson = json['location'];
    return CourseSummary(
      id: json['id'].toString(),
      clubName: (json['club_name'] as String?) ?? '',
      courseName: (json['course_name'] as String?) ?? '',
      location: locationJson is Map
          ? CourseLocation.fromJson(Map<String, dynamic>.from(locationJson))
          : null,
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
    final locationJson = json['location'];
    final teesJson = json['tees'];

    List<TeeBox> parseGenderTees(String gender) {
      if (teesJson is! Map) return const [];
      final raw = teesJson[gender];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map(
            (tee) =>
                TeeBox.fromJson(Map<String, dynamic>.from(tee), gender: gender),
          )
          .toList();
    }

    return Course(
      id: json['id'].toString(),
      clubName: (json['club_name'] as String?) ?? '',
      courseName: (json['course_name'] as String?) ?? '',
      location: locationJson is Map
          ? CourseLocation.fromJson(Map<String, dynamic>.from(locationJson))
          : null,
      maleTees: List<TeeBox>.unmodifiable(parseGenderTees('male')),
      femaleTees: List<TeeBox>.unmodifiable(parseGenderTees('female')),
    );
  }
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
