import '../models/hole.dart';
import '../models/round.dart';

const List<int> defaultCoursePars = [
  4,
  4,
  3,
  5,
  4,
  4,
  3,
  5,
  4,
  4,
  4,
  3,
  5,
  4,
  4,
  3,
  5,
  4,
];

List<Hole> buildDefaultHoles(RoundLength length) {
  final holeCount = length == RoundLength.nine ? 9 : 18;
  return List.generate(holeCount, (i) {
    final par = defaultCoursePars[i];
    return Hole(number: i + 1, par: par, fairwayHit: par == 3 ? null : false);
  });
}

// Placeholder for 18-hole course. Eventually replace with API data
Round buildSampleRound() {
  return Round(
    courseName: 'Sample Course',
    length: RoundLength.eighteen,
    holes: buildDefaultHoles(RoundLength.eighteen),
  );
}
