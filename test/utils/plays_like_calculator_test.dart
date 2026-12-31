import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/services/weather_service.dart';
import 'package:scratch/utils/plays_like_calculator.dart';

void main() {
  final now = DateTime.utc(2026, 6, 15, 14, 0);

  group('PlaysLikeCalculator', () {
    test(
      'calculates uphill (+elev/3.0) and downhill (-|elev|/3.5) slope deltas',
      () {
        final uphill = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          elevationDiffFeet: 18.0, // +6.0 yds
        );
        expect(uphill.hasAdjustments, isTrue);
        expect(uphill.slopeDeltaYards, closeTo(6.0, 0.01));
        expect(uphill.windDeltaYards, 0.0);
        expect(uphill.tempDeltaYards, 0.0);
        expect(uphill.playsLikeYards, 156);

        final downhill = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          elevationDiffFeet: -21.0, // -6.0 yds
        );
        expect(downhill.slopeDeltaYards, closeTo(-6.0, 0.01));
        expect(downhill.playsLikeYards, 144);
      },
    );

    test(
      'applies +1.0%/mph headwind, -0.5%/mph tailwind, and signed crosswind components',
      () {
        // Straight headwind: shooting North (0°), wind blowing FROM North (0°) at 10 mph, 70°F.
        final headwind = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 70,
            windSpeedMph: 10,
            windDirectionDeg: 0,
            fetchedAt: now,
          ),
        );
        expect(headwind.headwindMph, closeTo(10.0, 0.01));
        expect(headwind.crosswindMph, closeTo(0.0, 0.01));
        expect(headwind.windDeltaYards, closeTo(15.0, 0.01)); // +10% of 150
        expect(headwind.tempDeltaYards, closeTo(0.0, 0.01));
        expect(headwind.playsLikeYards, 165);

        // Straight tailwind: shooting North (0°), wind blowing FROM South (180°) at 10 mph, 70°F.
        final tailwind = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 70,
            windSpeedMph: 10,
            windDirectionDeg: 180,
            fetchedAt: now,
          ),
        );
        expect(tailwind.headwindMph, closeTo(-10.0, 0.01));
        expect(tailwind.windDeltaYards, closeTo(-7.5, 0.01)); // -5% of 150
        expect(tailwind.playsLikeYards, 143); // 142.5 rounds to 143

        // Pure Right-to-Left crosswind: shooting North (0°), wind FROM East (90°).
        final rtl = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 70,
            windSpeedMph: 12,
            windDirectionDeg: 90,
            fetchedAt: now,
          ),
        );
        expect(rtl.headwindMph, closeTo(0.0, 0.01));
        expect(rtl.crosswindMph, closeTo(12.0, 0.01));
        expect(rtl.windDeltaYards, closeTo(0.0, 0.01));
        expect(rtl.playsLikeYards, 150);

        // Pure Left-to-Right crosswind: shooting North (0°), wind FROM West (270°).
        final ltr = PlaysLikeCalculator.calculate(
          actualYards: 150,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 70,
            windSpeedMph: 12,
            windDirectionDeg: 270,
            fetchedAt: now,
          ),
        );
        expect(ltr.headwindMph, closeTo(0.0, 0.01));
        expect(ltr.crosswindMph, closeTo(-12.0, 0.01));
      },
    );

    test(
      'applies air-density temperature adjustment relative to 70°F (colder plays longer, warmer shorter)',
      () {
        final cold = PlaysLikeCalculator.calculate(
          actualYards: 200,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 50, // -20°F -> +3.0% of 200 = +6.0y
            windSpeedMph: 0,
            windDirectionDeg: 0,
            fetchedAt: now,
          ),
        );
        expect(cold.tempDeltaYards, closeTo(6.0, 0.01));
        expect(cold.playsLikeYards, 206);

        final hot = PlaysLikeCalculator.calculate(
          actualYards: 200,
          shotBearingDeg: 0,
          weather: CourseWeather(
            temperatureF: 90, // +20°F -> -3.0% of 200 = -6.0y
            windSpeedMph: 0,
            windDirectionDeg: 0,
            fetchedAt: now,
          ),
        );
        expect(hot.tempDeltaYards, closeTo(-6.0, 0.01));
        expect(hot.playsLikeYards, 194);
      },
    );

    test(
      'computes screen-relative wind arrow rotation (windFrom + 180 - holeBearing) % 360',
      () {
        // Eastbound hole (holeBearing = 90°):
        // Straight headwind FROM East (90°) blows West -> straight DOWN on screen (180°).
        expect(
          PlaysLikeCalculator.computeWindArrowRotationDeg(
            windFromDeg: 90,
            holeBearingDeg: 90,
          ),
          closeTo(180.0, 0.01),
        );

        // Straight tailwind FROM West (270°) blows East -> straight UP on screen (0°).
        expect(
          PlaysLikeCalculator.computeWindArrowRotationDeg(
            windFromDeg: 270,
            holeBearingDeg: 90,
          ),
          closeTo(0.0, 0.01),
        );

        // Right-to-Left crosswind on Eastbound hole: wind FROM South (180°) blows North -> LEFT on screen (270°).
        expect(
          PlaysLikeCalculator.computeWindArrowRotationDeg(
            windFromDeg: 180,
            holeBearingDeg: 90,
          ),
          closeTo(270.0, 0.01),
        );

        // Left-to-Right crosswind on Eastbound hole: wind FROM North (0°) blows South -> RIGHT on screen (90°).
        expect(
          PlaysLikeCalculator.computeWindArrowRotationDeg(
            windFromDeg: 0,
            holeBearingDeg: 90,
          ),
          closeTo(90.0, 0.01),
        );
      },
    );

    test('combines slope, wind, and temperature cleanly', () {
      final combined = PlaysLikeCalculator.calculate(
        actualYards: 150,
        shotBearingDeg: 90, // Eastbound
        holeBearingDeg: 90,
        elevationDiffFeet: 15.0, // +5.0y uphill
        weather: CourseWeather(
          temperatureF: 60, // +1.5% = +2.25y
          windSpeedMph: 10,
          windDirectionDeg: 90, // Straight headwind = +15.0y
          fetchedAt: now,
        ),
      );
      // 150 + 5.0 + 15.0 + 2.25 = 172.25 -> 172y
      expect(combined.playsLikeYards, 172);
      expect(combined.netDeltaYards, 22);
      expect(combined.windArrowRotationDeg, closeTo(180.0, 0.01));
    });
  });
}
