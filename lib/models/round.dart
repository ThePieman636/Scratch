import 'hole.dart'; // Round needs to know what a hole is
import 'shot.dart';

// How many holes this round has
enum RoundLength {
  nine,
  eighteen,
} // enum restricts the value to only 2 options

// One full round: which course, how long, and holes played
class Round {
  final String? id;
  final String courseName;
  final DateTime datePlayed;
  final RoundLength length;
  final List<Hole> holes;
  final List<Shot> shots;

  Round({
    this.id,
    required this.courseName,
    DateTime? datePlayed,
    required this.length,
    required this.holes,
    this.shots = const [],
  }) : datePlayed = datePlayed ?? DateTime.now();

  Round copyWith({
    String? id,
    String? courseName,
    DateTime? datePlayed,
    RoundLength? length,
    List<Hole>? holes,
    List<Shot>? shots,
  }) {
    return Round(
      id: id ?? this.id,
      courseName: courseName ?? this.courseName,
      datePlayed: datePlayed ?? this.datePlayed,
      length: length ?? this.length,
      holes: holes ?? this.holes,
      shots: shots ?? this.shots,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'courseName': courseName,
      'datePlayed': datePlayed.toIso8601String(),
      'length': length.name,
      'holes': holes.map((hole) => hole.toJson()).toList(),
      'shots': shots.map((shot) => shot.toJson()).toList(),
    };
  }

  factory Round.fromJson(Map<String, dynamic> json) {
    final rawShots = json['shots'] as List<dynamic>? ?? const <dynamic>[];
    return Round(
      id: json['id'] as String?,
      courseName: json['courseName'] as String,
      datePlayed: DateTime.parse(json['datePlayed'] as String),
      length: RoundLength.values.byName(json['length'] as String),
      holes: (json['holes'] as List<dynamic>)
          .map((hole) => Hole.fromJson(Map<String, dynamic>.from(hole as Map)))
          .toList(),
      shots: rawShots
          .map((shot) => Shot.fromJson(Map<String, dynamic>.from(shot as Map)))
          .toList(),
    );
  }

  List<Shot> shotsForHole(int holeNumber) =>
      shots.where((shot) => shot.holeNumber == holeNumber).toList();

  // Score calculations
  int get frontNineTotal => holes
      .take(9)
      .fold(
        0,
        (sum, hole) => sum + hole.score,
      ); // .take(9) grabs the first 9 items from holes

  int get backNineTotal => holes
      .skip(9)
      .fold(
        0,
        (sum, hole) => sum + hole.score,
      ); // .skip(9) skips the first 9 items and grabs the rest

  int get totalScore =>
      holes.fold(0, (sum, hole) => sum + hole.score); // Gets the total score

  int get scoreToPar => holes
      .where((hole) => hole.score > 0)
      .fold(0, (sum, hole) => sum + (hole.score - hole.par));

  int get totalPutts => holes.fold(0, (sum, hole) => sum + hole.putts);

  int get greensInRegulation =>
      holes.where((hole) => hole.greenInRegulation).length;

  int get fairwaysHit =>
      holes.where((hole) => hole.par != 3 && hole.fairwayHit == true).length;
}
