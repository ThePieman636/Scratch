import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/hole.dart';
import '../models/round.dart';
import '../models/shot.dart';
import '../models/user_club.dart';
import '../providers/hole_pins_provider.dart';
import '../providers/round_provider.dart';
import '../providers/user_clubs_provider.dart';
import '../services/location_service.dart';
import '../services/wakelock_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hole_map_view.dart';
import '../widgets/ui/glass_surface.dart';
import '../widgets/ui/score_badge.dart';
import '../widgets/ui/scratch_card.dart';
import 'my_bag_screen.dart';
import 'summary_screen.dart';

class ScorecardScreen extends ConsumerStatefulWidget {
  const ScorecardScreen({super.key});

  @override
  ConsumerState<ScorecardScreen> createState() => _ScorecardScreenState();
}

class _ScorecardScreenState extends ConsumerState<ScorecardScreen> {
  int currentHole = 0; // Which hole we're looking at. Stays in local UI State
  bool _isCapturingGps = false;
  bool _keepScreenAwake = true;
  late final WakelockService _wakelockService;
  String? _locationError;
  String? _lastShotMessage;

  @override
  void initState() {
    super.initState();
    _wakelockService = ref.read(wakelockServiceProvider);
    unawaited(_wakelockService.enable());
  }

  @override
  void dispose() {
    unawaited(_wakelockService.disable());
    super.dispose();
  }

  void _toggleKeepScreenAwake() {
    final next = !_keepScreenAwake;
    setState(() => _keepScreenAwake = next);
    unawaited(next ? _wakelockService.enable() : _wakelockService.disable());
  }

  void _stepHoleScore(int holeIndex, {required bool increment}) {
    HapticFeedback.lightImpact();
    ref
        .read(roundProvider.notifier)
        .stepHoleScore(holeIndex, increment: increment);
  }

  String _formatScoreToPar(int scoreToPar) {
    if (scoreToPar == 0) return 'E';
    return scoreToPar > 0 ? '+$scoreToPar' : '$scoreToPar';
  }

  Color _scoreToParColor(BuildContext context, int scoreToPar) {
    final scratchColors = ScratchColors.of(context);
    if (scoreToPar <= -2) return scratchColors.eagle;
    if (scoreToPar < 0) return scratchColors.birdie;
    if (scoreToPar > 0) return scratchColors.bogey;
    return Colors.white;
  }

  void _navigateToSummary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SummaryScreen()),
    );
  }

  Future<void> _handleStartShot(int holeNumber) async {
    if (_isCapturingGps) return;

    final selectedClub = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final colorScheme = Theme.of(context).colorScheme;
            final userClubs =
                sheetRef.watch(userClubsProvider).value ?? const <UserClub>[];
            final hasCustomBag = userClubs.isNotEmpty;

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          hasCustomBag ? 'Select Club from Bag' : 'Select Club',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => showAddClubsSheet(context),
                          child: Text(hasCustomBag ? 'Edit Bag' : 'Add Clubs'),
                        ),
                      ],
                    ),
                    if (!hasCustomBag) ...[
                      Text(
                        'Your bag is empty — pick a default club below or add your own clubs anytime.',
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ] else
                      const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: hasCustomBag
                          ? userClubs
                                .map(
                                  (club) => ActionChip(
                                    label: Text(
                                      club.targetYardage != null
                                          ? '${club.name} (${club.targetYardage} yds)'
                                          : club.name,
                                      style: AppTheme.tabular(
                                        const TextStyle(),
                                      ),
                                    ),
                                    onPressed: () => Navigator.of(
                                      sheetContext,
                                    ).pop(club.name),
                                  ),
                                )
                                .toList()
                          : standardGolfClubs
                                .map(
                                  (club) => ActionChip(
                                    label: Text(club),
                                    onPressed: () =>
                                        Navigator.of(sheetContext).pop(club),
                                  ),
                                )
                                .toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (selectedClub == null || !mounted) return;

    setState(() {
      _isCapturingGps = true;
      _locationError = null;
      _lastShotMessage = null;
    });

    try {
      final position = await ref
          .read(locationServiceProvider)
          .getCurrentPosition();
      if (!mounted) return;
      ref
          .read(pendingShotProvider.notifier)
          .start(
            PendingShot(
              holeNumber: holeNumber,
              club: selectedClub,
              startLat: position.latitude,
              startLng: position.longitude,
            ),
          );
    } on LocationException catch (error) {
      if (!mounted) return;
      setState(() => _locationError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _locationError =
            'Unable to capture GPS location. Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() => _isCapturingGps = false);
      }
    }
  }

  Future<void> _handleEndShot(PendingShot pending) async {
    if (_isCapturingGps) return;

    setState(() {
      _isCapturingGps = true;
      _locationError = null;
    });

    try {
      final locationService = ref.read(locationServiceProvider);
      final endPosition = await locationService.getCurrentPosition();
      final distanceYards = locationService.distanceInYards(
        startLat: pending.startLat,
        startLng: pending.startLng,
        endLat: endPosition.latitude,
        endLng: endPosition.longitude,
      );

      if (!mounted) return;
      ref
          .read(roundProvider.notifier)
          .addShot(
            holeNumber: pending.holeNumber,
            club: pending.club,
            startLat: pending.startLat,
            startLng: pending.startLng,
            endLat: endPosition.latitude,
            endLng: endPosition.longitude,
            distanceYards: distanceYards,
          );
      ref.read(pendingShotProvider.notifier).clear();
      setState(() {
        _lastShotMessage = 'Logged ${pending.club} — $distanceYards yds';
      });
    } on LocationException catch (error) {
      if (!mounted) return;
      setState(() => _locationError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _locationError =
            'Unable to capture ending GPS location. Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() => _isCapturingGps = false);
      }
    }
  }

  Future<void> _showAddScoreSheet(int holeIndex) async {
    final shouldFinish = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final colorScheme = Theme.of(context).colorScheme;
            final round = sheetRef.watch(roundProvider);
            final clampedIndex = holeIndex.clamp(0, round.holes.length - 1);
            final hole = round.holes[clampedIndex];
            final holeShots = round.shotsForHole(hole.number);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hole ${hole.number}',
                            style: AppTheme.tabular(
                              TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          Text(
                            hole.yardage != null
                                ? 'Par ${hole.par} • ${hole.yardage} yds'
                                : 'Par ${hole.par}',
                            style: AppTheme.tabular(
                              TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Strokes (- / +)
                  _buildSheetStepperCard(
                    context: context,
                    label: 'Strokes',
                    value: hole.score,
                    valueKey: const ValueKey('scorecard-strokes-value'),
                    decreaseIcon: Icons.remove_circle_outline,
                    increaseIcon: Icons.add_circle_outline,
                    decreaseTooltip: 'Decrease strokes',
                    increaseTooltip: 'Increase strokes',
                    onDecrease: () => sheetRef
                        .read(roundProvider.notifier)
                        .changeScore(clampedIndex, -1),
                    onIncrease: () => sheetRef
                        .read(roundProvider.notifier)
                        .changeScore(clampedIndex, 1),
                  ),
                  const SizedBox(height: 12),

                  // Putts (- / +)
                  _buildSheetStepperCard(
                    context: context,
                    label: 'Putts',
                    value: hole.putts,
                    valueKey: const ValueKey('scorecard-putts-value'),
                    decreaseIcon: Icons.remove,
                    increaseIcon: Icons.add,
                    decreaseTooltip: 'Decrease putts',
                    increaseTooltip: 'Increase putts',
                    onDecrease: () => sheetRef
                        .read(roundProvider.notifier)
                        .changePutts(clampedIndex, -1),
                    onIncrease: () => sheetRef
                        .read(roundProvider.notifier)
                        .changePutts(clampedIndex, 1),
                  ),
                  const SizedBox(height: 12),

                  // Fairway & GIR toggles
                  Row(
                    children: [
                      // Fairway hit doesn't apply on par 3s.
                      if (hole.par != 3) ...[
                        Expanded(
                          child: _StatToggleTile(
                            label: 'Fairway',
                            isActive: hole.fairwayHit == true,
                            onTap: () => sheetRef
                                .read(roundProvider.notifier)
                                .toggleFairwayHit(clampedIndex),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: _StatToggleTile(
                          label: 'GIR',
                          isActive: hole.greenInRegulation,
                          onTap: () => sheetRef
                              .read(roundProvider.notifier)
                              .toggleGreenInRegulation(clampedIndex),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Hole Shots List
                  _buildHoleShotsCard(
                    context: context,
                    sheetRef: sheetRef,
                    holeNumber: hole.number,
                    holeShots: holeShots,
                  ),
                  const SizedBox(height: 20),

                  FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    child: const Text('Finish Round'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (shouldFinish == true && mounted) {
      _navigateToSummary();
    }
  }

  Future<void> _showFullScorecardSheet() async {
    final result = await showModalBottomSheet<({int? selectHole, bool finish})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final colorScheme = Theme.of(context).colorScheme;
            final round = sheetRef.watch(roundProvider);
            final scoreToParText = _formatScoreToPar(round.scoreToPar);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              round.courseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Scorecard • Total ${round.totalScore} ($scoreToParText)',
                              style: AppTheme.tabular(
                                TextStyle(
                                  fontSize: 13,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.onSurfaceVariant,
                        ),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(round.holes.length, (index) {
                      final hole = round.holes[index];
                      final isSelected = index == currentHole;
                      return _HoleSummaryChip(
                        hole: hole,
                        isSelected: isSelected,
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop((selectHole: index, finish: false)),
                      );
                    }),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Navigator.of(
                      sheetContext,
                    ).pop((selectHole: null, finish: true)),
                    child: const Text('Finish Round'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;
    if (result.selectHole != null) {
      setState(() {
        currentHole = result.selectHole!;
        _locationError = null;
        _lastShotMessage = null;
      });
    } else if (result.finish) {
      _navigateToSummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    // ref.watch rebuilds this widget any time roundProvider's state changes
    final round = ref.watch(roundProvider);
    final pendingShot = ref.watch(pendingShotProvider);
    final holeIndex = currentHole.clamp(0, round.holes.length - 1);
    final hole = round.holes[holeIndex];
    final colorScheme = Theme.of(context).colorScheme;
    final bottomSafePadding = MediaQuery.paddingOf(context).bottom;
    final hasBottomNotice = _locationError != null || _lastShotMessage != null;
    final bottomHudPadding =
        bottomSafePadding + (hasBottomNotice ? 132.0 : 96.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Full-screen edge-to-edge satellite hole map
          Positioned.fill(
            child: HoleMapView(
              courseKey: round.courseKey,
              courseName: round.courseName,
              holeExpectations: buildHoleScorecardExpectations(round.holes),
              holeNumber: hole.number,
              holePar: hole.par,
              holeYardage: hole.yardage,
              totalHoles: round.holes.length,
              fallbackLatitude: round.courseLatitude,
              fallbackLongitude: round.courseLongitude,
              bottomHudPadding: bottomHudPadding,
              isKeepScreenAwake: _keepScreenAwake,
              onToggleKeepScreenAwake: _toggleKeepScreenAwake,
              onBack: () => Navigator.of(context).maybePop(),
              onOpenFullScorecard: _showFullScorecardSheet,
              onPreviousHole: holeIndex > 0
                  ? () => setState(() {
                      currentHole = holeIndex - 1;
                      _locationError = null;
                      _lastShotMessage = null;
                    })
                  : null,
              onNextHole: holeIndex < round.holes.length - 1
                  ? () => setState(() {
                      currentHole = holeIndex + 1;
                      _locationError = null;
                      _lastShotMessage = null;
                    })
                  : null,
            ),
          ),

          // Floating frosted-glass rounded bottom dock
          Positioned(
            left: 12,
            right: 12,
            bottom: bottomSafePadding + 10,
            child: _buildFloatingBottomDock(
              round: round,
              hole: hole,
              holeIndex: holeIndex,
              pendingShot: pendingShot,
              colorScheme: colorScheme,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingBottomDock({
    required Round round,
    required Hole hole,
    required int holeIndex,
    required PendingShot? pendingShot,
    required ColorScheme colorScheme,
  }) {
    final isFinalHole = holeIndex == round.holes.length - 1;
    final int? holeToPar = hole.score > 0 ? hole.score - hole.par : null;

    return GlassSurface(
      key: const ValueKey('scorecard-bottom-bar'),
      borderRadius: BorderRadius.circular(24),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_locationError != null) ...[
            _buildNoticeStrip(
              text: _locationError!,
              color: colorScheme.error,
              onDismiss: () => setState(() => _locationError = null),
            ),
            const SizedBox(height: 8),
          ] else if (_lastShotMessage != null) ...[
            _buildNoticeStrip(
              text: _lastShotMessage!,
              color: colorScheme.primary,
              onDismiss: () => setState(() => _lastShotMessage = null),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              // Left: Inline Carbon & White GlassSurface stroke stepper pill
              _InlineStrokeStepperPill(
                score: hole.score,
                toParText: holeToPar != null
                    ? _formatScoreToPar(holeToPar)
                    : null,
                toParColor: holeToPar != null
                    ? _scoreToParColor(context, holeToPar)
                    : Colors.white54,
                accentColor: colorScheme.primary,
                onDecrement: () => _stepHoleScore(holeIndex, increment: false),
                onIncrement: () => _stepHoleScore(holeIndex, increment: true),
                onTapCenter: () => _showAddScoreSheet(holeIndex),
              ),
              const SizedBox(width: 8),

              // Right: Streamlined Track Shot / End Shot + Stats (or emerald Finish on final hole)
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pendingShot == null)
                          OutlinedButton.icon(
                            key: const ValueKey('hud-track-shot-button'),
                            onPressed: _isCapturingGps
                                ? null
                                : () => _handleStartShot(hole.number),
                            icon: _isCapturingGps
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.my_location, size: 15),
                            label: const Text('Track Shot'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0x38FFFFFF)),
                              backgroundColor: const Color(0x26FFFFFF),
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _isCapturingGps
                                    ? null
                                    : () => _handleEndShot(pendingShot),
                                icon: _isCapturingGps
                                    ? SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: colorScheme.primary,
                                        ),
                                      )
                                    : const Icon(Icons.flag_rounded, size: 15),
                                label: const Text('End Shot'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colorScheme.primary,
                                  side: BorderSide(color: colorScheme.primary),
                                  backgroundColor: colorScheme.primary
                                      .withValues(alpha: 0.14),
                                  minimumSize: const Size(0, 40),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Cancel shot',
                                icon: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Colors.white70,
                                ),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 26,
                                  minHeight: 36,
                                ),
                                onPressed: _isCapturingGps
                                    ? null
                                    : () => ref
                                          .read(pendingShotProvider.notifier)
                                          .clear(),
                              ),
                            ],
                          ),
                        const SizedBox(width: 6),
                        if (isFinalHole)
                          FilledButton(
                            key: const ValueKey('hud-finish-button'),
                            onPressed: _navigateToSummary,
                            style: FilledButton.styleFrom(
                              backgroundColor: colorScheme.primary,
                              foregroundColor: colorScheme.onPrimary,
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            child: const Text('Finish'),
                          )
                        else
                          OutlinedButton.icon(
                            key: const ValueKey('hud-stats-button'),
                            onPressed: () => _showAddScoreSheet(holeIndex),
                            icon: const Icon(Icons.tune_rounded, size: 15),
                            label: const Text('Stats'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0x30FFFFFF)),
                              backgroundColor: const Color(0x18FFFFFF),
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNoticeStrip({
    required String text,
    required Color color,
    required VoidCallback onDismiss,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Dismiss notice',
          icon: const Icon(Icons.close, size: 16, color: Colors.white60),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          onPressed: onDismiss,
        ),
      ],
    );
  }

  Widget _buildSheetStepperCard({
    required BuildContext context,
    required String label,
    required int value,
    required Key valueKey,
    required IconData decreaseIcon,
    required IconData increaseIcon,
    required String decreaseTooltip,
    required String increaseTooltip,
    required VoidCallback onDecrease,
    required VoidCallback onIncrease,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: decreaseTooltip,
            visualDensity: VisualDensity.compact,
            color: colorScheme.onSurfaceVariant,
            icon: Icon(decreaseIcon),
            onPressed: onDecrease,
          ),
          SizedBox(
            width: 44,
            child: Text(
              '$value',
              key: valueKey,
              textAlign: TextAlign.center,
              style: AppTheme.tabular(
                TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: increaseTooltip,
            visualDensity: VisualDensity.compact,
            color: colorScheme.primary,
            icon: Icon(increaseIcon),
            onPressed: onIncrease,
          ),
        ],
      ),
    );
  }

  Widget _buildHoleShotsCard({
    required BuildContext context,
    required WidgetRef sheetRef,
    required int holeNumber,
    required List<Shot> holeShots,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      borderRadius: 14,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Shots on Hole $holeNumber',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${holeShots.length} logged',
                style: AppTheme.tabular(
                  TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (holeShots.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'No shots logged on this hole yet. Use Track Shot on the map bar to record distances.',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            const Divider(),
            const SizedBox(height: 6),
            ...holeShots.map((shot) {
              final clubLabel = shot.club ?? 'Shot';
              final distanceLabel = shot.distanceYards != null
                  ? '${shot.distanceYards} yds'
                  : '—';
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '#${shot.shotNumber} $clubLabel — $distanceLabel',
                        style: AppTheme.tabular(
                          TextStyle(fontSize: 14, color: colorScheme.onSurface),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      tooltip: 'Delete shot',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => sheetRef
                          .read(roundProvider.notifier)
                          .deleteShot(
                            holeNumber: shot.holeNumber,
                            shotNumber: shot.shotNumber,
                          ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _StatToggleTile extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _StatToggleTile({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      backgroundColor: isActive
          ? colorScheme.primary.withValues(alpha: 0.12)
          : colorScheme.surface,
      borderColor: isActive ? colorScheme.primary : colorScheme.outline,
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isActive ? Icons.check_circle : Icons.circle_outlined,
            size: 18,
            color: isActive
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isActive
                    ? colorScheme.onSurface
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HoleSummaryChip extends StatelessWidget {
  final Hole hole;
  final bool isSelected;
  final VoidCallback onTap;

  const _HoleSummaryChip({
    required this.hole,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScratchCard(
      borderRadius: 12,
      padding: EdgeInsets.zero,
      backgroundColor: isSelected
          ? colorScheme.primary.withValues(alpha: 0.14)
          : colorScheme.surface,
      borderColor: isSelected ? colorScheme.primary : colorScheme.outline,
      borderWidth: isSelected ? 1.5 : 1,
      onTap: onTap,
      child: SizedBox(
        width: 68,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'H${hole.number}',
                style: AppTheme.tabular(
                  TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              ScoreBadge(
                score: hole.score,
                par: hole.par,
                size: 28,
                fontSize: 14,
              ),
              const SizedBox(height: 4),
              Text(
                'Par ${hole.par}',
                style: AppTheme.tabular(
                  TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineStrokeStepperPill extends StatelessWidget {
  final int score;
  final String? toParText;
  final Color toParColor;
  final Color accentColor;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onTapCenter;

  const _InlineStrokeStepperPill({
    required this.score,
    required this.toParText,
    required this.toParColor,
    required this.accentColor,
    required this.onDecrement,
    required this.onIncrement,
    required this.onTapCenter,
  });

  @override
  Widget build(BuildContext context) {
    final isScored = score > 0;

    return GlassSurface(
      key: const ValueKey('hud-stroke-stepper-pill'),
      borderRadius: BorderRadius.circular(20),
      fillColor: const Color(0x99111315),
      borderColor: const Color(0x2EFFFFFF),
      blurSigma: 12.0,
      padding: EdgeInsets.zero,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('hud-strokes-decrement'),
            tooltip: 'Decrease strokes',
            icon: const Icon(
              Icons.remove_rounded,
              size: 18,
              color: Colors.white,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: onDecrement,
          ),
          Tooltip(
            message: 'Hole details & stats',
            child: InkWell(
              key: const ValueKey('hud-stroke-pill-center'),
              onTap: onTapCenter,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        isScored ? '$score' : '–',
                        key: const ValueKey('hud-hole-strokes'),
                        style: AppTheme.tabular(
                          TextStyle(
                            fontSize: isScored ? 18 : 22,
                            fontWeight: FontWeight.w800,
                            color: isScored ? Colors.white : Colors.white54,
                            height: 1.0,
                          ),
                        ),
                      ),
                      if (isScored && toParText != null) ...[
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: toParColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: toParColor.withValues(alpha: 0.5),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            toParText!,
                            key: const ValueKey('hud-hole-to-par-badge'),
                            style: AppTheme.tabular(
                              TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: toParColor,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('hud-strokes-increment'),
            tooltip: 'Increase strokes',
            icon: Icon(Icons.add_rounded, size: 18, color: accentColor),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: onIncrement,
          ),
        ],
      ),
    );
  }
}
