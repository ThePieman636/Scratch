import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/hole.dart';
import '../models/round.dart';
import '../models/shot.dart';
import '../models/user_club.dart';
import '../providers/round_provider.dart';
import '../providers/user_clubs_provider.dart';
import '../services/location_service.dart';
import '../widgets/hole_map_view.dart';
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
  String? _locationError;
  String? _lastShotMessage;

  String _formatScoreToPar(int scoreToPar) {
    if (scoreToPar == 0) return 'E';
    return scoreToPar > 0 ? '+$scoreToPar' : '$scoreToPar';
  }

  Color _scoreToParColor(int scoreToPar) {
    if (scoreToPar < 0) return const Color(0xFF4CAF50);
    if (scoreToPar > 0) return const Color(0xFFFFB74D);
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
                padding: const EdgeInsets.all(16),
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
                            fontWeight: FontWeight.bold,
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
                          color: colorScheme.secondary,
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
      backgroundColor: const Color(0xFF141414),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final round = sheetRef.watch(roundProvider);
            final clampedIndex = holeIndex.clamp(0, round.holes.length - 1);
            final hole = round.holes[clampedIndex];
            final holeShots = round.shotsForHole(hole.number);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hole ${hole.number}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            hole.yardage != null
                                ? 'Par ${hole.par} • ${hole.yardage} yds'
                                : 'Par ${hole.par}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text(
                          'Done',
                          style: TextStyle(color: Color(0xFF4CAF50)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Strokes (- / +)
                  _buildSheetStepperCard(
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
                    sheetRef: sheetRef,
                    holeNumber: hole.number,
                    holeShots: holeShots,
                  ),
                  const SizedBox(height: 20),

                  ElevatedButton(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4CAF50),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
      backgroundColor: const Color(0xFF141414),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final round = sheetRef.watch(roundProvider);
            final scoreToParText = _formatScoreToPar(round.scoreToPar);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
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
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Scorecard • Total ${round.totalScore} ($scoreToParText)',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.white60,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text(
                          'Close',
                          style: TextStyle(color: Colors.white70),
                        ),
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
                  ElevatedButton(
                    onPressed: () => Navigator.of(
                      sheetContext,
                    ).pop((selectHole: null, finish: true)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4CAF50),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
        bottomSafePadding + (hasBottomNotice ? 116.0 : 84.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Full-screen edge-to-edge satellite hole map
          Positioned.fill(
            child: HoleMapView(
              courseKey: round.courseKey,
              holeNumber: hole.number,
              holePar: hole.par,
              holeYardage: hole.yardage,
              totalHoles: round.holes.length,
              fallbackLatitude: round.courseLatitude,
              fallbackLongitude: round.courseLongitude,
              bottomHudPadding: bottomHudPadding,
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

          // Slim docked bottom action bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildSlimBottomActionBar(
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

  Widget _buildSlimBottomActionBar({
    required Round round,
    required Hole hole,
    required int holeIndex,
    required PendingShot? pendingShot,
    required ColorScheme colorScheme,
  }) {
    final scoreToParText = _formatScoreToPar(round.scoreToPar);
    final scoreToParColor = _scoreToParColor(round.scoreToPar);

    return Container(
      key: const ValueKey('scorecard-bottom-bar'),
      decoration: const BoxDecoration(
        color: Color(0xEB101010),
        border: Border(top: BorderSide(color: Color(0x2EFFFFFF))),
        boxShadow: [
          BoxShadow(
            color: Color(0x88000000),
            blurRadius: 14,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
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
                  color: const Color(0xFF4CAF50),
                  onDismiss: () => setState(() => _lastShotMessage = null),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  // Left: current hole strokes + running round score-to-par
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${hole.score}',
                            key: const ValueKey('hud-hole-strokes'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scoreToParColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: scoreToParColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              scoreToParText,
                              key: const ValueKey('hud-round-score'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: scoreToParColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'STROKES',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),

                  // Center: Compact Track Shot / End Shot button
                  if (pendingShot == null)
                    OutlinedButton.icon(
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
                          : const Icon(Icons.my_location, size: 16),
                      label: const Text('Track Shot'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0x40FFFFFF)),
                        backgroundColor: const Color(0xFF1A1A1A),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13,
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
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFF4CAF50),
                                  ),
                                )
                              : const Icon(Icons.flag, size: 16),
                          label: const Text('End Shot'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF4CAF50),
                            side: const BorderSide(color: Color(0xFF4CAF50)),
                            backgroundColor: const Color(0xFF1A1A1A),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cancel shot',
                          icon: const Icon(
                            Icons.close,
                            size: 18,
                            color: Colors.white70,
                          ),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 30,
                          ),
                          onPressed: _isCapturingGps
                              ? null
                              : () => ref
                                    .read(pendingShotProvider.notifier)
                                    .clear(),
                        ),
                      ],
                    ),

                  const SizedBox(width: 8),

                  // Right: Primary emerald green Add Score button
                  ElevatedButton(
                    onPressed: () => _showAddScoreSheet(holeIndex),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4CAF50),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Add Score'),
                  ),
                ],
              ),
            ],
          ),
        ),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2E)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: decreaseTooltip,
            visualDensity: VisualDensity.compact,
            color: Colors.white70,
            icon: Icon(decreaseIcon),
            onPressed: onDecrease,
          ),
          SizedBox(
            width: 44,
            child: Text(
              '$value',
              key: valueKey,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          IconButton(
            tooltip: increaseTooltip,
            visualDensity: VisualDensity.compact,
            color: const Color(0xFF4CAF50),
            icon: Icon(increaseIcon),
            onPressed: onIncrease,
          ),
        ],
      ),
    );
  }

  Widget _buildHoleShotsCard({
    required WidgetRef sheetRef,
    required int holeNumber,
    required List<Shot> holeShots,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Shots on Hole $holeNumber',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const Spacer(),
              Text(
                '${holeShots.length} logged',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
          if (holeShots.isEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'No shots logged on this hole yet. Use Track Shot on the map bar to record distances.',
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ] else ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: Color(0xFF2E2E2E)),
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
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: Colors.white60,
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
    return Material(
      color: const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isActive ? const Color(0xFF4CAF50) : const Color(0xFF2E2E2E),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isActive ? Icons.check_circle : Icons.circle_outlined,
                size: 20,
                color: isActive ? const Color(0xFF4CAF50) : Colors.white60,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isActive ? Colors.white : Colors.white70,
                ),
              ),
            ],
          ),
        ),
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
    return Material(
      color: isSelected ? const Color(0x2E4CAF50) : const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected ? const Color(0xFF4CAF50) : const Color(0xFF2E2E2E),
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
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
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected
                        ? const Color(0xFF4CAF50)
                        : Colors.white70,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hole.score > 0 ? '${hole.score}' : '—',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  'Par ${hole.par}',
                  style: const TextStyle(fontSize: 10, color: Colors.white54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
