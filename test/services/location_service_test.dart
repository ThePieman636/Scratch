import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/services/location_service.dart';

void main() {
  group('LocationService.distanceInYards', () {
    const service = LocationService();

    test('returns 0 yards for identical coordinates', () {
      final yards = service.distanceInYards(
        startLat: 36.5685,
        startLng: -121.9490,
        endLat: 36.5685,
        endLng: -121.9490,
      );

      expect(yards, 0);
    });

    test('accurately converts great-circle distance in meters to yards', () {
      // 0.002 degrees of latitude is ~222.39 meters ≈ 243 yards.
      final yards = service.distanceInYards(
        startLat: 36.5685,
        startLng: -121.9490,
        endLat: 36.5705,
        endLng: -121.9490,
      );

      expect(yards, inInclusiveRange(240, 246));
    });
  });
}
