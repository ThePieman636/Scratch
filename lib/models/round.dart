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
}
