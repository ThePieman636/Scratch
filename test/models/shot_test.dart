import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/shot.dart';

void main() {
  group('Shot', () {
    test('toJson and fromJson round-trip preserves all fields', () {
      final timestamp = DateTime.utc(2026, 12, 2, 18, 30);
      final shot = Shot(
        id: 'shot-1',
        roundId: 'round-1',
        holeNumber: 1,
        shotNumber: 1,
        club: 'Driver',
        startLat: 36.5685,
        startLng: -121.9490,
        endLat: 36.5705,
        endLng: -121.9480,
        distanceYards: 262,
        createdAt: timestamp,
      );

      final restored = Shot.fromJson(shot.toJson());

      expect(restored.id, 'shot-1');
      expect(restored.roundId, 'round-1');
      expect(restored.holeNumber, 1);
      expect(restored.shotNumber, 1);
      expect(restored.club, 'Driver');
      expect(restored.startLat, 36.5685);
      expect(restored.startLng, -121.9490);
      expect(restored.endLat, 36.5705);
      expect(restored.endLng, -121.9480);
      expect(restored.distanceYards, 262);
      expect(restored.createdAt, timestamp);
    });

    test('copyWith updates selected fields immutably', () {
      final original = Shot(
        holeNumber: 3,
        shotNumber: 2,
        club: '7i',
        distanceYards: 165,
      );

      final updated = original.copyWith(
        roundId: 'round-99',
        shotNumber: 1,
        distanceYards: 170,
      );

      expect(updated.roundId, 'round-99');
      expect(updated.shotNumber, 1);
      expect(updated.club, '7i');
      expect(updated.distanceYards, 170);
      expect(original.shotNumber, 2);
      expect(original.distanceYards, 165);
    });
  });
}
