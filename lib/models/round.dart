import 'hole.dart'; // Round needs to know what a hole is

// How many holes this round as
enum RoundLength { nine, eighteen } //enum restricts the value to only 2 options

// One full round: which course, how long, and holes played
class Round {
  final String courseName;
  final RoundLength length;
  final List<Hole> holes;

  Round({required this.courseName, required this.length, required this.holes});

  Round copyWith({List<Hole>? holes}) {
    return Round(
      courseName: courseName,
      length: length,
      holes: holes ?? this.holes,
    );
  }
    // Score calulations
  int get frontNineTotal => holes.take(9).fold(0,(sum, hole) => sum + hole.score,); //.take(9) grabs the first 9 items from holes

  int get backNineTotal => holes.skip(9).fold(0,(sum, hole) => sum + hole.score,); // .skip(9) skips the first 9 items and grabs the rest
  
  int get totalScore => holes.fold(0, (sum, hole) => sum + hole.score); // Gets the total score
}
