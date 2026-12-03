import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/models/user_club.dart';

void main() {
  group('UserClub', () {
    test('toJson and fromJson round-trip preserves all Supabase columns', () {
      final createdAt = DateTime.utc(2026, 12, 3, 14, 0);
      final club = UserClub(
        id: 'club-uuid-1',
        userId: 'user-uuid-1',
        name: 'Driver',
        category: ClubCategory.wood,
        sortOrder: 10,
        targetYardage: 265,
        createdAt: createdAt,
      );

      final json = club.toJson();
      expect(json, {
        'id': 'club-uuid-1',
        'user_id': 'user-uuid-1',
        'name': 'Driver',
        'category': 'wood',
        'sort_order': 10,
        'target_yardage': 265,
        'created_at': '2026-12-03T14:00:00.000Z',
      });

      final restored = UserClub.fromJson(json);
      expect(restored.id, 'club-uuid-1');
      expect(restored.userId, 'user-uuid-1');
      expect(restored.name, 'Driver');
      expect(restored.category, ClubCategory.wood);
      expect(restored.sortOrder, 10);
      expect(restored.targetYardage, 265);
      expect(restored.createdAt, createdAt);
    });

    test('fromJson handles null target_yardage and camelCase aliases', () {
      final club = UserClub.fromJson({
        'id': 'club-2',
        'userId': 'user-2',
        'name': 'Putter',
        'category': 'putter',
        'sortOrder': 190,
        'targetYardage': null,
        'createdAt': '2026-12-03T14:05:00.000Z',
      });

      expect(club.id, 'club-2');
      expect(club.userId, 'user-2');
      expect(club.category, ClubCategory.putter);
      expect(club.sortOrder, 190);
      expect(club.targetYardage, isNull);
    });

    test('copyWith updates and clears targetYardage immutably', () {
      final original = UserClub(
        id: 'c1',
        name: '7i',
        category: ClubCategory.iron,
        sortOrder: 120,
        targetYardage: 165,
      );

      final updated = original.copyWith(targetYardage: 170);
      expect(updated.targetYardage, 170);
      expect(original.targetYardage, 165);

      final cleared = updated.copyWith(clearTargetYardage: true);
      expect(cleared.targetYardage, isNull);
      expect(cleared.name, '7i');
    });
  });
}
