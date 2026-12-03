import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/user_club_repository.dart';
import '../models/user_club.dart';

class UserClubsNotifier extends AsyncNotifier<List<UserClub>> {
  @override
  Future<List<UserClub>> build() async {
    return ref.read(userClubRepositoryProvider).fetchClubs();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(userClubRepositoryProvider).fetchClubs(),
    );
  }

  Future<void> addClub({
    required String name,
    required ClubCategory category,
    int? sortOrder,
    int? targetYardage,
  }) async {
    final saved = await ref
        .read(userClubRepositoryProvider)
        .addClub(
          name: name,
          category: category,
          sortOrder: sortOrder ?? category.defaultCustomSortOrder,
          targetYardage: targetYardage,
        );
    final current = state.value ?? const <UserClub>[];
    final updated = [...current, saved]..sort(compareUserClubs);
    state = AsyncData(List<UserClub>.unmodifiable(updated));
  }

  Future<void> togglePresetClub(ClubPreset preset) async {
    final current = state.value ?? const <UserClub>[];
    final existing = current
        .where((club) => club.name.toLowerCase() == preset.name.toLowerCase())
        .firstOrNull;
    if (existing?.id != null) {
      await deleteClub(existing!.id!);
      return;
    }
    await addClub(
      name: preset.name,
      category: preset.category,
      sortOrder: preset.sortOrder,
    );
  }

  Future<void> updateTargetYardage({
    required String id,
    int? targetYardage,
  }) async {
    final updatedClub = await ref
        .read(userClubRepositoryProvider)
        .updateTargetYardage(id: id, targetYardage: targetYardage);
    final current = state.value ?? const <UserClub>[];
    final updated =
        current.map((club) => club.id == id ? updatedClub : club).toList()
          ..sort(compareUserClubs);
    state = AsyncData(List<UserClub>.unmodifiable(updated));
  }

  Future<void> deleteClub(String id) async {
    await ref.read(userClubRepositoryProvider).deleteClub(id);
    final current = state.value ?? const <UserClub>[];
    state = AsyncData(
      List<UserClub>.unmodifiable(current.where((club) => club.id != id)),
    );
  }
}

final userClubsProvider =
    AsyncNotifierProvider<UserClubsNotifier, List<UserClub>>(
      UserClubsNotifier.new,
    );
