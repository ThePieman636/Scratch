import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_club.dart';
import '../providers/caddie_preferences_provider.dart';
import '../providers/user_clubs_provider.dart';
import '../theme/app_theme.dart';
import '../utils/caddie_planner.dart';
import '../widgets/ui/scratch_card.dart';
import '../widgets/ui/scratch_logo.dart';

Future<void> showAddClubsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const _AddClubsSheet(),
  );
}

class MyBagScreen extends ConsumerWidget {
  const MyBagScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clubsAsync = ref.watch(userClubsProvider);
    final caddiePrefs = ref.watch(caddiePreferencesProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final clubCount = clubsAsync.value?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('My Bag'),
            if (clubCount > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  '$clubCount',
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh bag',
            onPressed: () => ref.read(userClubsProvider.notifier).refresh(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddClubsSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Clubs'),
      ),
      body: SafeArea(
        child: clubsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ScratchCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load your bag.',
                      style: TextStyle(color: colorScheme.error),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => ref.invalidate(userClubsProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          data: (clubs) {
            final approachCard = _PreferredApproachCard(
              selectedYards: caddiePrefs.preferredApproachYards,
              onSelected: (yards) => ref
                  .read(caddiePreferencesProvider.notifier)
                  .setPreferredApproachYards(yards),
            );

            if (clubs.isEmpty) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                children: [
                  approachCard,
                  const SizedBox(height: 24),
                  _EmptyBagState(colorScheme: colorScheme),
                ],
              );
            }

            final groupedSections = <Widget>[
              approachCard,
              const SizedBox(height: 4),
            ];
            for (final category in ClubCategory.values) {
              final categoryClubs = clubs
                  .where((club) => club.category == category)
                  .toList();
              if (categoryClubs.isEmpty) continue;

              groupedSections.add(
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                  child: Text(
                    category.displayLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              );

              for (final club in categoryClubs) {
                groupedSections.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ClubCard(
                      club: club,
                      onEditYardage: club.id == null
                          ? null
                          : () => _showEditYardageDialog(context, ref, club),
                      onDelete: club.id == null
                          ? null
                          : () => _deleteClub(context, ref, club.id!),
                    ),
                  ),
                );
              }
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: groupedSections,
            );
          },
        ),
      ),
    );
  }

  Future<void> _deleteClub(
    BuildContext context,
    WidgetRef ref,
    String clubId,
  ) async {
    try {
      await ref.read(userClubsProvider.notifier).deleteClub(clubId);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to delete club.'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _showEditYardageDialog(
    BuildContext context,
    WidgetRef ref,
    UserClub club,
  ) async {
    final result = await showDialog<({int? yardage})>(
      context: context,
      builder: (_) => _EditTargetYardageDialog(club: club),
    );

    if (result == null || club.id == null) return;

    try {
      await ref
          .read(userClubsProvider.notifier)
          .updateTargetYardage(id: club.id!, targetYardage: result.yardage);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to update target yardage.'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }
}

class _EditTargetYardageDialog extends StatefulWidget {
  final UserClub club;

  const _EditTargetYardageDialog({required this.club});

  @override
  State<_EditTargetYardageDialog> createState() =>
      _EditTargetYardageDialogState();
}

class _EditTargetYardageDialogState extends State<_EditTargetYardageDialog> {
  late final TextEditingController _controller;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.club.targetYardage?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      Navigator.of(context).pop((yardage: null));
      return;
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      setState(() {
        _validationError = 'Enter a valid yardage';
      });
      return;
    }
    Navigator.of(context).pop((yardage: parsed));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.club.name} Target Yardage'),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Target Yardage (yds)',
          hintText: 'Leave blank to clear',
          errorText: _validationError,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _EmptyBagState extends StatelessWidget {
  final ColorScheme colorScheme;

  const _EmptyBagState({required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ScratchCard(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ScratchLogo(height: 40, opacity: 0.14),
              const SizedBox(height: 18),
              Text(
                'Your bag is empty',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tap Add Clubs to build your custom bag and track target yardages.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClubCard extends StatelessWidget {
  final UserClub club;
  final VoidCallback? onEditYardage;
  final VoidCallback? onDelete;

  const _ClubCard({required this.club, this.onEditYardage, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      onTap: onEditYardage,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  club.name,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  club.targetYardage != null
                      ? '${club.targetYardage} yds'
                      : 'Set target yardage',
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 13,
                      fontWeight: club.targetYardage != null
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: club.targetYardage != null
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (onEditYardage != null)
            IconButton(
              icon: Icon(
                Icons.edit_outlined,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              tooltip: 'Edit yardage',
              onPressed: onEditYardage,
            ),
          if (onDelete != null)
            IconButton(
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              tooltip: 'Delete club',
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}

class _AddClubsSheet extends ConsumerStatefulWidget {
  const _AddClubsSheet();

  @override
  ConsumerState<_AddClubsSheet> createState() => _AddClubsSheetState();
}

class _AddClubsSheetState extends ConsumerState<_AddClubsSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _yardageController = TextEditingController();
  ClubCategory _selectedCategory = ClubCategory.iron;
  final Set<String> _pendingPresets = {};
  bool _isAddingCustom = false;
  String? _sheetError;

  @override
  void dispose() {
    _nameController.dispose();
    _yardageController.dispose();
    super.dispose();
  }

  Future<void> _togglePreset(ClubPreset preset) async {
    if (_pendingPresets.contains(preset.name)) return;
    setState(() {
      _pendingPresets.add(preset.name);
      _sheetError = null;
    });
    try {
      await ref.read(userClubsProvider.notifier).togglePresetClub(preset);
    } catch (_) {
      if (mounted) {
        setState(() {
          _sheetError = 'Could not update ${preset.name}. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _pendingPresets.remove(preset.name);
        });
      }
    }
  }

  Future<void> _submitCustomClub() async {
    if (_isAddingCustom || !_formKey.currentState!.validate()) return;

    final yardageText = _yardageController.text.trim();
    final targetYardage = yardageText.isEmpty ? null : int.parse(yardageText);

    setState(() {
      _isAddingCustom = true;
      _sheetError = null;
    });

    try {
      await ref
          .read(userClubsProvider.notifier)
          .addClub(
            name: _nameController.text.trim(),
            category: _selectedCategory,
            targetYardage: targetYardage,
          );
      if (!mounted) return;
      _nameController.clear();
      _yardageController.clear();
    } catch (_) {
      if (mounted) {
        setState(() {
          _sheetError = 'Failed to add custom club. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isAddingCustom = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final clubs = ref.watch(userClubsProvider).value ?? const <UserClub>[];
    final ownedNames = clubs.map((c) => c.name.toLowerCase()).toSet();
    final colorScheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Add Clubs',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ],
            ),
            Text(
              'Tap presets to quickly add or remove clubs from your bag.',
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (_sheetError != null) ...[
              const SizedBox(height: 8),
              Text(
                _sheetError!,
                style: TextStyle(fontSize: 13, color: colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: presetGolfClubs.map((preset) {
                final isSelected = ownedNames.contains(
                  preset.name.toLowerCase(),
                );
                return FilterChip(
                  label: Text(preset.name),
                  selected: isSelected,
                  onSelected: _pendingPresets.contains(preset.name)
                      ? null
                      : (_) => _togglePreset(preset),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 14),
            Text(
              'Add Custom Club',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Club Name',
                      hintText: 'e.g. 2i, 56° Wedge, Mini Driver',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter a club name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<ClubCategory>(
                          initialValue: _selectedCategory,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                          ),
                          items: ClubCategory.values
                              .map(
                                (category) => DropdownMenuItem<ClubCategory>(
                                  value: category,
                                  child: Text(category.displayLabel),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _selectedCategory = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _yardageController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Target yds (opt.)',
                            hintText: 'e.g. 210',
                          ),
                          validator: (value) {
                            final trimmed = value?.trim() ?? '';
                            if (trimmed.isEmpty) return null;
                            final parsed = int.tryParse(trimmed);
                            if (parsed == null || parsed <= 0) {
                              return 'Valid #';
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: _isAddingCustom ? null : _submitCustomClub,
                    child: const Text('Add Custom Club'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreferredApproachCard extends StatelessWidget {
  final int selectedYards;
  final ValueChanged<int> onSelected;

  const _PreferredApproachCard({
    required this.selectedYards,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      key: const ValueKey('my-bag-preferred-approach-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Preferred Approach Distance',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  '${selectedYards}y',
                  key: const ValueKey('my-bag-preferred-approach-value'),
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Target distance left for Pocket Caddie Smart Layups',
            style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: preferredApproachPresets.map((yards) {
              final isSelected = selectedYards == yards;
              return ChoiceChip(
                key: ValueKey('my-bag-approach-chip-$yards'),
                label: Text(
                  '${yards}y',
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? colorScheme.onPrimary
                          : colorScheme.onSurface,
                    ),
                  ),
                ),
                selected: isSelected,
                selectedColor: colorScheme.primary,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => onSelected(yards),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
