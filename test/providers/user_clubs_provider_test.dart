import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/data/user_club_repository.dart';
import 'package:scratch/models/user_club.dart';
import 'package:scratch/providers/user_clubs_provider.dart';

void main() {
  group('UserClubsNotifier', () {
    late InMemoryUserClubRepository repository;
    late ProviderContainer container;

    setUp(() {
      repository = InMemoryUserClubRepository();
      container = ProviderContainer(
        overrides: [userClubRepositoryProvider.overrideWithValue(repository)],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('fetches clubs ordered by sortOrder then createdAt', () async {
      final seededRepo = InMemoryUserClubRepository(
        initialClubs: [
          UserClub(
            id: 'c-putter',
            name: 'Putter',
            category: ClubCategory.putter,
            sortOrder: 190,
            createdAt: DateTime.utc(2026, 12, 1),
          ),
          UserClub(
            id: 'c-7i-later',
            name: '7i (Alt)',
            category: ClubCategory.iron,
            sortOrder: 120,
            createdAt: DateTime.utc(2026, 12, 2),
          ),
          UserClub(
            id: 'c-7i-earlier',
            name: '7i',
            category: ClubCategory.iron,
            sortOrder: 120,
            createdAt: DateTime.utc(2026, 12, 1),
          ),
          UserClub(
            id: 'c-driver',
            name: 'Driver',
            category: ClubCategory.wood,
            sortOrder: 10,
            createdAt: DateTime.utc(2026, 12, 3),
          ),
        ],
      );
      final seededContainer = ProviderContainer(
        overrides: [userClubRepositoryProvider.overrideWithValue(seededRepo)],
      );
      addTearDown(seededContainer.dispose);

      final clubs = await seededContainer.read(userClubsProvider.future);
      expect(clubs.map((c) => c.id).toList(), [
        'c-driver',
        'c-7i-earlier',
        'c-7i-later',
        'c-putter',
      ]);
    });

    test('togglePresetClub adds and removes clubs cleanly', () async {
      await container.read(userClubsProvider.future);
      final notifier = container.read(userClubsProvider.notifier);

      final driverPreset = presetGolfClubs.first; // Driver
      final putterPreset = presetGolfClubs.last; // Putter

      await notifier.togglePresetClub(putterPreset);
      await notifier.togglePresetClub(driverPreset);

      var clubs = container.read(userClubsProvider).requireValue;
      expect(clubs.map((c) => c.name).toList(), ['Driver', 'Putter']);

      // Toggling Driver again removes it.
      await notifier.togglePresetClub(driverPreset);
      clubs = container.read(userClubsProvider).requireValue;
      expect(clubs.map((c) => c.name).toList(), ['Putter']);
    });

    test('updateTargetYardage and deleteClub persist changes', () async {
      await container.read(userClubsProvider.future);
      final notifier = container.read(userClubsProvider.notifier);

      await notifier.addClub(
        name: '56° Wedge',
        category: ClubCategory.wedge,
        targetYardage: 100,
      );

      final added = container.read(userClubsProvider).requireValue.single;
      expect(added.targetYardage, 100);

      await notifier.updateTargetYardage(id: added.id!, targetYardage: 105);
      expect(
        container.read(userClubsProvider).requireValue.single.targetYardage,
        105,
      );

      await notifier.updateTargetYardage(id: added.id!, targetYardage: null);
      expect(
        container.read(userClubsProvider).requireValue.single.targetYardage,
        isNull,
      );

      await notifier.deleteClub(added.id!);
      expect(container.read(userClubsProvider).requireValue, isEmpty);
      expect(await repository.fetchClubs(), isEmpty);
    });
  });
}
