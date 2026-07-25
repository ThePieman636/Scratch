// Represents a sing hole: Fixed values for hole number and par plus whatever the player enters

class Hole {
  final int number; // finale: sets it and never changes
  final int par;

  int score; // Changes as the round is played
  int putts;
  bool fairwayHit;
  bool greenInRegulation;

  Hole({
    required this.number,
    required this.par,
    this.score = 0,
    this.putts = 0,
    this.fairwayHit = false,
    this.greenInRegulation = false,
  });

  Hole copyWith({
    int? score,
    int? putts,
    bool? fairwayHit,
    bool? greenInRegulation,
  }) {
    return Hole(
      number: number,
      par: par,
      score: score ?? this.score,
      putts: putts ?? this.putts,
      fairwayHit: fairwayHit ?? this.fairwayHit,
      greenInRegulation: greenInRegulation ?? this.greenInRegulation,
    );
  }
}
