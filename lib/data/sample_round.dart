import '../models/hole.dart';
import '../models/round.dart';

//Placehold for 18-hole course. Eventually replace with API data
Round buildSampleRound() {
  final pars = [4, 4, 3, 5, 4, 4, 3, 5, 4, 4, 4, 3, 5, 4, 4, 3, 5, 4];

  return Round(
    courseName: 'Sample Course',
    length: RoundLength.eighteen,
    holes: List.generate(pars.length, (i) => Hole(number: i + 1, par: pars[i])),
  );
}