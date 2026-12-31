import 'dart:math' as math;

import '../services/weather_service.dart';

/// Structured breakdown of slope, wind, and air-density ("Plays Like") yardage
/// adjustments for a golf shot.
class PlaysLikeResult {
  /// Flat straight-line GPS/map distance in yards.
  final int actualYards;

  /// Effective playing distance in yards after slope, wind, and temperature.
  final int playsLikeYards;

  /// Slope adjustment in yards (positive = uphill plays longer).
  final double slopeDeltaYards;

  /// Wind adjustment in yards (positive = headwind plays longer).
  final double windDeltaYards;

  /// Air-density / temperature adjustment in yards (positive = colder air plays longer).
  final double tempDeltaYards;

  /// Elevation change in feet (`targetElevFt - originElevFt`), if known.
  final double? elevationDiffFeet;

  /// Headwind component in mph (`> 0` headwind, `< 0` tailwind).
  final double headwindMph;

  /// Crosswind component in mph (`> 0` blowing Right-to-Left, `< 0` Left-to-Right).
  final double crosswindMph;

  /// Screen-relative clockwise rotation angle in degrees `[0, 360)` pointing in
  /// the direction the wind is blowing on a hole-oriented map:
  /// `(windFromDeg + 180 - holeBearingDeg) % 360`.
  ///
  /// Example: a straight headwind (wind coming FROM the green) produces `180°`
  /// (arrow pointing down toward the tee); a straight tailwind produces `0°`
  /// (arrow pointing straight up toward the green).
  final double windArrowRotationDeg;

  /// Whether at least one environmental input (weather or elevation) was used.
  final bool hasAdjustments;

  const PlaysLikeResult({
    required this.actualYards,
    required this.playsLikeYards,
    required this.slopeDeltaYards,
    required this.windDeltaYards,
    required this.tempDeltaYards,
    this.elevationDiffFeet,
    required this.headwindMph,
    required this.crosswindMph,
    required this.windArrowRotationDeg,
    required this.hasAdjustments,
  });

  /// Net signed adjustment in yards (`playsLikeYards - actualYards`).
  int get netDeltaYards => playsLikeYards - actualYards;
}

/// Pure-Dart golf physics engine computing "Plays Like" distances from
/// elevation change, meteorological wind, and air temperature.
class PlaysLikeCalculator {
  static const double referenceTemperatureF = 70.0;
  static const double uphillFeetPerYard = 3.0;
  static const double downhillFeetPerYard = 3.5;
  static const double headwindPercentPerMph = 0.01; // +1.0% per mph headwind
  static const double tailwindPercentPerMph = 0.005; // -0.5% per mph tailwind
  static const double tempPercentPerDegreeF = 0.0015; // ±0.15% per °F vs 70°F

  /// Computes the screen-relative wind arrow rotation in `[0, 360)` degrees
  /// so an upward-pointing icon (`0°`) rotates to point in the direction the
  /// wind is blowing relative to a hole oriented upward along [holeBearingDeg].
  static double computeWindArrowRotationDeg({
    required double windFromDeg,
    required double holeBearingDeg,
  }) {
    final raw = (windFromDeg + 180.0 - holeBearingDeg) % 360.0;
    return raw < 0 ? raw + 360.0 : raw;
  }

  /// Calculates the Plays Like distance and component breakdown.
  ///
  /// - [actualYards]: Straight-line shot distance in yards.
  /// - [shotBearingDeg]: Compass bearing from shot origin to target (`0..360`).
  /// - [holeBearingDeg]: Compass bearing used to orient the map screen
  ///   (defaults to [shotBearingDeg] when omitted).
  /// - [elevationDiffFeet]: `targetElevationFeet - originElevationFeet`.
  /// - [weather]: Optional live [CourseWeather] snapshot.
  static PlaysLikeResult calculate({
    required int actualYards,
    required double shotBearingDeg,
    double? holeBearingDeg,
    double? elevationDiffFeet,
    CourseWeather? weather,
  }) {
    final hasElevation =
        elevationDiffFeet != null && elevationDiffFeet.isFinite;
    final hasWeather = weather != null;
    final hasAdjustments = hasElevation || hasWeather;

    final screenRefBearing = holeBearingDeg ?? shotBearingDeg;
    final windArrowRotationDeg = hasWeather
        ? computeWindArrowRotationDeg(
            windFromDeg: weather.windDirectionDeg,
            holeBearingDeg: screenRefBearing,
          )
        : 0.0;

    if (actualYards <= 0) {
      return PlaysLikeResult(
        actualYards: 0,
        playsLikeYards: 0,
        slopeDeltaYards: 0.0,
        windDeltaYards: 0.0,
        tempDeltaYards: 0.0,
        elevationDiffFeet: hasElevation ? elevationDiffFeet : null,
        headwindMph: 0.0,
        crosswindMph: 0.0,
        windArrowRotationDeg: windArrowRotationDeg,
        hasAdjustments: hasAdjustments,
      );
    }

    // 1. Slope adjustment (feet -> yards).
    double slopeDeltaYards = 0.0;
    if (hasElevation) {
      if (elevationDiffFeet > 0) {
        slopeDeltaYards = elevationDiffFeet / uphillFeetPerYard;
      } else if (elevationDiffFeet < 0) {
        slopeDeltaYards = -(elevationDiffFeet.abs() / downhillFeetPerYard);
      }
    }

    // 2. Wind adjustment (meteorological "from" convention).
    double headwindMph = 0.0;
    double crosswindMph = 0.0;
    double windDeltaYards = 0.0;
    if (hasWeather) {
      final rad = (weather.windDirectionDeg - shotBearingDeg) * math.pi / 180.0;
      headwindMph = weather.windSpeedMph * math.cos(rad);
      crosswindMph = weather.windSpeedMph * math.sin(rad);

      if (headwindMph >= 0) {
        windDeltaYards = actualYards * headwindPercentPerMph * headwindMph;
      } else {
        // headwindMph is negative (tailwind), reducing effective playing distance.
        windDeltaYards = actualYards * tailwindPercentPerMph * headwindMph;
      }
    }

    // 3. Temperature / air-density adjustment relative to 70°F.
    double tempDeltaYards = 0.0;
    if (hasWeather) {
      tempDeltaYards =
          actualYards *
          tempPercentPerDegreeF *
          (referenceTemperatureF - weather.temperatureF);
    }

    final adjusted =
        actualYards + slopeDeltaYards + windDeltaYards + tempDeltaYards;
    final playsLikeYards = math.max(1, adjusted.round());

    return PlaysLikeResult(
      actualYards: actualYards,
      playsLikeYards: playsLikeYards,
      slopeDeltaYards: slopeDeltaYards,
      windDeltaYards: windDeltaYards,
      tempDeltaYards: tempDeltaYards,
      elevationDiffFeet: hasElevation ? elevationDiffFeet : null,
      headwindMph: headwindMph,
      crosswindMph: crosswindMph,
      windArrowRotationDeg: windArrowRotationDeg,
      hasAdjustments: hasAdjustments,
    );
  }
}
