// Represents a single hole: Fixed values for hole number and par plus whatever the player enters

class Hole {
  final int number; // final: sets it and never changes
  final int par;
  final int? yardage;
  final int score;
  final int putts;
  final bool? fairwayHit;
  final bool greenInRegulation;

  const Hole({
    required this.number,
    required this.par,
    this.yardage,
    this.score = 0,
    this.putts = 0,
    this.fairwayHit,
    this.greenInRegulation = false,
  });

  Hole copyWith({
    int? yardage,
    int? score,
    int? putts,
    bool? fairwayHit,
    bool? greenInRegulation,
  }) {
    return Hole(
      number: number,
      par: par,
      yardage: yardage ?? this.yardage,
      score: score ?? this.score,
      putts: putts ?? this.putts,
      fairwayHit: fairwayHit ?? this.fairwayHit,
      greenInRegulation: greenInRegulation ?? this.greenInRegulation,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'number': number,
      'par': par,
      'yardage': yardage,
      'score': score,
      'putts': putts,
      'fairwayHit': fairwayHit,
      'greenInRegulation': greenInRegulation,
    };
  }

  factory Hole.fromJson(Map<String, dynamic> json) {
    return Hole(
      number: json['number'] as int,
      par: json['par'] as int,
      yardage: json['yardage'] as int?,
      score: (json['score'] as int?) ?? 0,
      putts: (json['putts'] as int?) ?? 0,
      fairwayHit: json['fairwayHit'] as bool?,
      greenInRegulation: (json['greenInRegulation'] as bool?) ?? false,
    );
  }
}
