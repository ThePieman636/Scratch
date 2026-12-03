import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/hole.dart';

void main() {
  group('Hole', () {
    test(
      'defaults score/putts to 0, yardage/fairwayHit to null, GIR to false',
      () {
        const hole = Hole(number: 3, par: 3);

        expect(hole.number, 3);
        expect(hole.par, 3);
        expect(hole.yardage, isNull);
        expect(hole.score, 0);
        expect(hole.putts, 0);
        expect(hole.fairwayHit, isNull);
        expect(hole.greenInRegulation, isFalse);
      },
    );

    test('copyWith returns updated copy while preserving unchanged fields', () {
      const original = Hole(
        number: 1,
        par: 4,
        yardage: 410,
        score: 4,
        putts: 2,
        fairwayHit: false,
        greenInRegulation: true,
      );

      final updated = original.copyWith(
        yardage: 425,
        score: 3,
        fairwayHit: true,
      );

      expect(updated.number, 1);
      expect(updated.par, 4);
      expect(updated.yardage, 425);
      expect(updated.score, 3);
      expect(updated.putts, 2);
      expect(updated.fairwayHit, isTrue);
      expect(updated.greenInRegulation, isTrue);
      // Original remains immutable
      expect(original.yardage, 410);
      expect(original.score, 4);
      expect(original.fairwayHit, isFalse);
    });

    test(
      'toJson and fromJson round-trip with non-null and null yardage/fairwayHit',
      () {
        const par4 = Hole(
          number: 1,
          par: 4,
          yardage: 415,
          score: 5,
          putts: 2,
          fairwayHit: true,
          greenInRegulation: false,
        );
        const par3 = Hole(
          number: 3,
          par: 3,
          score: 3,
          putts: 1,
          fairwayHit: null,
          greenInRegulation: true,
        );

        final par4Restored = Hole.fromJson(par4.toJson());
        final par3Restored = Hole.fromJson(par3.toJson());

        expect(par4Restored.number, 1);
        expect(par4Restored.par, 4);
        expect(par4Restored.yardage, 415);
        expect(par4Restored.score, 5);
        expect(par4Restored.putts, 2);
        expect(par4Restored.fairwayHit, isTrue);
        expect(par4Restored.greenInRegulation, isFalse);

        expect(par3Restored.number, 3);
        expect(par3Restored.par, 3);
        expect(par3Restored.yardage, isNull);
        expect(par3Restored.score, 3);
        expect(par3Restored.putts, 1);
        expect(par3Restored.fairwayHit, isNull);
        expect(par3Restored.greenInRegulation, isTrue);
      },
    );
  });
}
