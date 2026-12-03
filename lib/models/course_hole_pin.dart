import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../services/location_service.dart';

/// Returns a normalized course identifier used as `course_key` in Supabase:
/// uses [courseId] if non-empty, otherwise falls back to trimmed lowercase [courseName].
String normalizeCourseKey({String? courseId, required String courseName}) {
  final trimmedId = courseId?.trim();
  if (trimmedId != null && trimmedId.isNotEmpty) {
    return trimmedId.toLowerCase();
  }
  return courseName.trim().toLowerCase();
}

/// Computes the rounded yardage between two latitude/longitude coordinates
/// using `Geolocator.distanceBetween(...) * 1.09361`.
int calculateYardageBetween({
  required double startLat,
  required double startLng,
  required double endLat,
  required double endLng,
}) {
  final meters = Geolocator.distanceBetween(startLat, startLng, endLat, endLng);
  return (meters * metersToYardsFactor).round();
}

class CourseHolePin {
  final String? id;
  final String courseKey;
  final int holeNumber;
  final double? teeLat;
  final double? teeLng;
  final double? greenLat;
  final double? greenLng;
  final String? updatedBy;
  final DateTime updatedAt;

  CourseHolePin({
    this.id,
    required this.courseKey,
    required this.holeNumber,
    this.teeLat,
    this.teeLng,
    this.greenLat,
    this.greenLng,
    this.updatedBy,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  bool get hasTee => teeLat != null && teeLng != null;
  bool get hasGreen => greenLat != null && greenLng != null;

  LatLng? get teePosition => hasTee ? LatLng(teeLat!, teeLng!) : null;
  LatLng? get greenPosition => hasGreen ? LatLng(greenLat!, greenLng!) : null;

  /// Distance in yards from Tee pin to Green pin when both pins are set.
  int? get teeToGreenYards {
    if (!hasTee || !hasGreen) return null;
    return calculateYardageBetween(
      startLat: teeLat!,
      startLng: teeLng!,
      endLat: greenLat!,
      endLng: greenLng!,
    );
  }

  /// Distance in yards from [from] to the saved Green pin, or `null` if no Green pin is set.
  int? distanceToGreenYards(LatLng from) {
    if (!hasGreen) return null;
    return calculateYardageBetween(
      startLat: from.latitude,
      startLng: from.longitude,
      endLat: greenLat!,
      endLng: greenLng!,
    );
  }

  CourseHolePin copyWith({
    String? id,
    String? courseKey,
    int? holeNumber,
    double? teeLat,
    double? teeLng,
    bool clearTee = false,
    double? greenLat,
    double? greenLng,
    bool clearGreen = false,
    String? updatedBy,
    DateTime? updatedAt,
  }) {
    return CourseHolePin(
      id: id ?? this.id,
      courseKey: courseKey ?? this.courseKey,
      holeNumber: holeNumber ?? this.holeNumber,
      teeLat: clearTee ? null : (teeLat ?? this.teeLat),
      teeLng: clearTee ? null : (teeLng ?? this.teeLng),
      greenLat: clearGreen ? null : (greenLat ?? this.greenLat),
      greenLng: clearGreen ? null : (greenLng ?? this.greenLng),
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      'course_key': courseKey,
      'hole_number': holeNumber,
      'tee_lat': teeLat,
      'tee_lng': teeLng,
      'green_lat': greenLat,
      'green_lng': greenLng,
      if (updatedBy != null) 'updated_by': updatedBy,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory CourseHolePin.fromJson(Map<String, dynamic> json) {
    final rawCourseKey = (json['course_key'] ?? json['courseKey']) as String;
    final rawHoleNumber = json['hole_number'] ?? json['holeNumber'];
    final rawTeeLat = json['tee_lat'] ?? json['teeLat'];
    final rawTeeLng = json['tee_lng'] ?? json['teeLng'];
    final rawGreenLat = json['green_lat'] ?? json['greenLat'];
    final rawGreenLng = json['green_lng'] ?? json['greenLng'];
    final rawUpdatedBy = (json['updated_by'] ?? json['updatedBy']) as String?;
    final rawUpdatedAt = (json['updated_at'] ?? json['updatedAt']) as String?;

    return CourseHolePin(
      id: json['id'] as String?,
      courseKey: rawCourseKey,
      holeNumber: (rawHoleNumber as num).toInt(),
      teeLat: rawTeeLat is num ? rawTeeLat.toDouble() : null,
      teeLng: rawTeeLng is num ? rawTeeLng.toDouble() : null,
      greenLat: rawGreenLat is num ? rawGreenLat.toDouble() : null,
      greenLng: rawGreenLng is num ? rawGreenLng.toDouble() : null,
      updatedBy: rawUpdatedBy,
      updatedAt: rawUpdatedAt != null
          ? DateTime.parse(rawUpdatedAt)
          : DateTime.now().toUtc(),
    );
  }
}
