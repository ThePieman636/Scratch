//Keep scores and track them in the scorecard
import 'package:isar/isar.dart';

part 'scorecard.g.dart';

@collection
class Scorecard {
  Id id = Isar.autoIncrement;
  late String courseName;
  late DateTime datePlayed;
  List<int> scores = [];
  List<int> putts = [];
  List<bool> fairwaysHit = [];
}
