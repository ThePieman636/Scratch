import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/services/location_service.dart';

void main() {
  group('normalizeCourseKey', () {
    test('prefers trimmed lowercase courseId when present', () {
      expect(
        normalizeCourseKey(
          courseId: '  Course-123  ',
          courseName: 'Pebble Beach Golf Links',
        ),
        'course-123',
      );
    });

    test(
      'falls back to trimmed lowercase courseName when courseId is blank',
      () {
        expect(
          normalizeCourseKey(
            courseId: '   ',
            courseName: '  Pebble Beach Golf Links  ',
          ),
          'pebble beach golf links',
        );
        expect(
          normalizeCourseKey(courseName: 'Augusta National'),
          'augusta national',
        );
      },
    );
  });

  group('CourseHolePin', () {
    test('toJson and fromJson round-trip preserves all Supabase columns', () {
      final updatedAt = DateTime.utc(2026, 12, 3, 18, 30);
      final pin = CourseHolePin(
        id: 'pin-uuid-1',
        courseKey: 'pebble beach',
        holeNumber: 7,
        teeLat: 36.5681,
        teeLng: -121.9495,
        greenLat: 36.5690,
        greenLng: -121.9495,
        updatedBy: 'user-uuid-1',
        updatedAt: updatedAt,
      );

      final json = pin.toJson();
      expect(json, {
        'id': 'pin-uuid-1',
        'course_key': 'pebble beach',
        'hole_number': 7,
        'tee_lat': 36.5681,
        'tee_lng': -121.9495,
        'green_lat': 36.5690,
        'green_lng': -121.9495,
        'updated_by': 'user-uuid-1',
        'updated_at': '2026-12-03T18:30:00.000Z',
      });

      final restored = CourseHolePin.fromJson(json);
      expect(restored.id, 'pin-uuid-1');
      expect(restored.courseKey, 'pebble beach');
      expect(restored.holeNumber, 7);
      expect(restored.teeLat, 36.5681);
      expect(restored.teeLng, -121.9495);
      expect(restored.greenLat, 36.5690);
      expect(restored.greenLng, -121.9495);
      expect(restored.updatedBy, 'user-uuid-1');
      expect(restored.updatedAt, updatedAt);
      expect(restored.hasTee, isTrue);
      expect(restored.hasGreen, isTrue);
    });

    test('fromJson handles nullable coordinates and camelCase aliases', () {
      final pin = CourseHolePin.fromJson({
        'id': 'pin-2',
        'courseKey': 'st andrews',
        'holeNumber': 18,
        'teeLat': null,
        'teeLng': null,
        'greenLat': 56.3433,
        'greenLng': -2.8024,
        'updatedBy': 'user-2',
        'updatedAt': '2026-12-03T19:00:00.000Z',
      });

      expect(pin.hasTee, isFalse);
      expect(pin.teePosition, isNull);
      expect(pin.hasGreen, isTrue);
      expect(pin.greenPosition, const LatLng(56.3433, -2.8024));
    });

    test('copyWith updates and clears tee or green pins immutably', () {
      final pin = CourseHolePin(
        courseKey: 'cypress point',
        holeNumber: 16,
        teeLat: 36.5800,
        teeLng: -121.9700,
        greenLat: 36.5818,
        greenLng: -121.9700,
      );

      final clearedTee = pin.copyWith(clearTee: true);
      expect(clearedTee.hasTee, isFalse);
      expect(clearedTee.hasGreen, isTrue);
      expect(pin.hasTee, isTrue);

      final clearedGreen = pin.copyWith(clearGreen: true);
      expect(clearedGreen.hasGreen, isFalse);
      expect(clearedGreen.hasTee, isTrue);
    });

    test('yardage calculations match Geolocator.distanceBetween * 1.09361', () {
      const teeLat = 36.5680;
      const teeLng = -121.9490;
      const greenLat = 36.5700;
      const greenLng = -121.9490;
      const playerPos = LatLng(36.5690, -121.9490);

      final pin = CourseHolePin(
        courseKey: 'pebble beach',
        holeNumber: 1,
        teeLat: teeLat,
        teeLng: teeLng,
        greenLat: greenLat,
        greenLng: greenLng,
      );

      final expectedTeeToGreen =
          (Geolocator.distanceBetween(teeLat, teeLng, greenLat, greenLng) *
                  metersToYardsFactor)
              .round();
      final expectedPlayerToGreen =
          (Geolocator.distanceBetween(
                    playerPos.latitude,
                    playerPos.longitude,
                    greenLat,
                    greenLng,
                  ) *
                  metersToYardsFactor)
              .round();

      expect(pin.teeToGreenYards, expectedTeeToGreen);
      expect(pin.teeToGreenYards, inInclusiveRange(240, 246));
      expect(pin.distanceToGreenYards(playerPos), expectedPlayerToGreen);
      expect(pin.distanceToGreenYards(playerPos), inInclusiveRange(120, 124));
      expect(
        calculateYardageBetween(
          startLat: greenLat,
          startLng: greenLng,
          endLat: greenLat,
          endLng: greenLng,
        ),
        0,
      );

      final noGreenPin = pin.copyWith(clearGreen: true);
      expect(noGreenPin.teeToGreenYards, isNull);
      expect(noGreenPin.distanceToGreenYards(playerPos), isNull);
    });
  });
}
