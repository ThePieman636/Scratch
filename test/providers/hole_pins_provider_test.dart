import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/data/hole_pin_repository.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/providers/hole_pins_provider.dart';

void main() {
  group('CourseHolePinsNotifier', () {
    late InMemoryHolePinRepository repository;
    late ProviderContainer container;

    setUp(() {
      repository = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'pin-1',
            courseKey: 'pebble beach',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9490,
          ),
        ],
      );
      container = ProviderContainer(
        overrides: [holePinRepositoryProvider.overrideWithValue(repository)],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('fetches existing pins keyed by holeNumber', () async {
      final pins = await container.read(
        courseHolePinsProvider('pebble beach').future,
      );

      expect(pins.length, 1);
      expect(pins[1]?.teeLat, 36.5680);
      expect(
        container
            .read(holePinProvider((courseKey: 'pebble beach', holeNumber: 1)))
            ?.id,
        'pin-1',
      );
    });

    test(
      'setGreenPin and setTeePin upsert while preserving opposite pin',
      () async {
        await container.read(courseHolePinsProvider('pebble beach').future);
        final notifier = container.read(
          courseHolePinsProvider('pebble beach').notifier,
        );

        // Adding green pin to hole 1 preserves the existing tee pin.
        await notifier.setGreenPin(holeNumber: 1, lat: 36.5700, lng: -121.9485);
        final hole1 = container
            .read(courseHolePinsProvider('pebble beach'))
            .requireValue[1]!;
        expect(hole1.id, 'pin-1');
        expect(hole1.teeLat, 36.5680);
        expect(hole1.greenLat, 36.5700);
        expect(hole1.greenLng, -121.9485);

        // Setting tee pin on hole 2 creates a new row, then setting green preserves it.
        await notifier.setTeePin(holeNumber: 2, lat: 36.5710, lng: -121.9480);
        await notifier.setGreenPin(holeNumber: 2, lat: 36.5725, lng: -121.9475);

        final persisted = await repository.fetchPinsForCourse('pebble beach');
        expect(persisted.length, 2);
        expect(persisted[2]?.teeLat, 36.5710);
        expect(persisted[2]?.greenLat, 36.5725);
      },
    );
  });
}
