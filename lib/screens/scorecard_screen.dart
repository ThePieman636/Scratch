import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/hole.dart';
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
  static const double _collapsedSheetSize = 0.25;
  static const double _minSheetSize = 0.22;
  static const double _expandedSheetSize = 0.80;
  static const double _maxSheetSize = 0.85;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  int currentHole = 0; // Which hole we're looking at. Stays in local UI State
  bool _isCapturingGps = false;
  String? _locationError;
  String? _lastShotMessage;

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  void _toggleSheetExpanded() {
    if (!_sheetController.isAttached) return;
    final target = _sheetController.size > 0.5
        ? _collapsedSheetSize
        : _expandedSheetSize;
    _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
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

  @override
  Widget build(BuildContext context) {
    // ref.watch rebuilds this widget any time roundProvider's state changes
    final round = ref.watch(roundProvider);
    final pendingShot = ref.watch(pendingShotProvider);
    final holeIndex = currentHole.clamp(0, round.holes.length - 1);
    final hole = round.holes[holeIndex];
    final holeShots = round.shotsForHole(hole.number);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(round.courseName),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final controlsBottomPadding =
              constraints.maxHeight * _collapsedSheetSize + 14;

          return Stack(
            children: [
              // Base layer: full-screen satellite hole map
              Positioned.fill(
                child: HoleMapView(
                  courseKey: round.courseKey,
                  holeNumber: hole.number,
                  holePar: hole.par,
                  holeYardage: hole.yardage,
                  totalHoles: round.holes.length,
                  fallbackLatitude: round.courseLatitude,
                  fallbackLongitude: round.courseLongitude,
                  controlsBottomPadding: controlsBottomPadding,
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

              // Foreground layer: draggable scorecard & shot-tracking bottom sheet
              DraggableScrollableSheet(
                key: const ValueKey('scorecard-bottom-sheet'),
                controller: _sheetController,
                initialChildSize: _collapsedSheetSize,
                minChildSize: _minSheetSize,
                maxChildSize: _maxSheetSize,
                snap: true,
                snapSizes: const [_collapsedSheetSize, _expandedSheetSize],
                builder: (context, scrollController) {
                  return Container(
                    decoration: const BoxDecoration(
                      color: Color(0xF5121212),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      border: Border(
                        top: BorderSide(color: Color(0xFF2E2E2E)),
                        left: BorderSide(color: Color(0xFF2E2E2E)),
                        right: BorderSide(color: Color(0xFF2E2E2E)),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x99000000),
                          blurRadius: 18,
                          offset: Offset(0, -4),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: SingleChildScrollView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Drag handle (tap also toggles collapsed/expanded)
                            GestureDetector(
                              key: const ValueKey('scorecard-sheet-handle'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _toggleSheetExpanded,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Center(
                                  child: Container(
                                    width: 40,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: Colors.white30,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Collapsed Row 1: Quick Strokes (- / +) stepper
                            _buildStrokesRow(hole: hole, holeIndex: holeIndex),
                            const SizedBox(height: 8),

                            // Collapsed Row 2: Track Shot / Start Shot controls
                            _buildTrackShotControls(
                              colorScheme: colorScheme,
                              holeNumber: hole.number,
                              pendingShot: pendingShot,
                            ),

                            // Expanded Scorecard Details
                            const SizedBox(height: 16),
                            const Divider(height: 1, color: Color(0xFF2A2A2A)),
                            const SizedBox(height: 16),

                            _buildPuttsRow(hole: hole, holeIndex: holeIndex),
                            const SizedBox(height: 16),

                            _buildFairwayAndGirRow(
                              hole: hole,
                              holeIndex: holeIndex,
                            ),
                            const SizedBox(height: 16),

                            _buildHoleShotsCard(
                              holeNumber: hole.number,
                              holeShots: holeShots,
                            ),
                            const SizedBox(height: 20),

                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const SummaryScreen(),
                                    ),
                                  );
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4CAF50),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                child: const Text('Finish Round'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStrokesRow({required Hole hole, required int holeIndex}) {
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Strokes',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            Text(
              'Hole ${hole.number} • Par ${hole.par}',
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ],
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Decrease strokes',
          iconSize: 32,
          visualDensity: VisualDensity.compact,
          color: Colors.white,
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: () =>
              ref.read(roundProvider.notifier).changeScore(holeIndex, -1),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${hole.score}',
            key: const ValueKey('scorecard-strokes-value'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Increase strokes',
          iconSize: 32,
          visualDensity: VisualDensity.compact,
          color: const Color(0xFF4CAF50),
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () =>
              ref.read(roundProvider.notifier).changeScore(holeIndex, 1),
        ),
      ],
    );
  }

  Widget _buildTrackShotControls({
    required ColorScheme colorScheme,
    required int holeNumber,
    required PendingShot? pendingShot,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pendingShot == null)
          Row(
            children: [
              const Icon(Icons.my_location, size: 18, color: Color(0xFF4CAF50)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _lastShotMessage ?? 'Track Shot',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _lastShotMessage != null
                        ? const Color(0xFF4CAF50)
                        : Colors.white70,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isCapturingGps
                    ? null
                    : () => _handleStartShot(holeNumber),
                icon: _isCapturingGps
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.play_arrow, size: 18),
                label: const Text('Start Shot'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4CAF50),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: Text(
                  pendingShot.holeNumber == holeNumber
                      ? 'Tracking ${pendingShot.club} — tap End Shot at your ball'
                      : 'Tracking ${pendingShot.club} on Hole ${pendingShot.holeNumber}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isCapturingGps
                    ? null
                    : () => _handleEndShot(pendingShot),
                icon: _isCapturingGps
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.flag, size: 16),
                label: const Text('End Shot'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4CAF50),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cancel shot',
                icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                visualDensity: VisualDensity.compact,
                onPressed: _isCapturingGps
                    ? null
                    : () => ref.read(pendingShotProvider.notifier).clear(),
              ),
            ],
          ),
        if (_locationError != null) ...[
          const SizedBox(height: 6),
          Text(
            _locationError!,
            style: TextStyle(fontSize: 12, color: colorScheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildPuttsRow({required Hole hole, required int holeIndex}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2E2E2E)),
      ),
      child: Row(
        children: [
          const Text(
            'Putts',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Decrease putts',
            visualDensity: VisualDensity.compact,
            color: Colors.white70,
            icon: const Icon(Icons.remove),
            onPressed: () =>
                ref.read(roundProvider.notifier).changePutts(holeIndex, -1),
          ),
          SizedBox(
            width: 36,
            child: Text(
              '${hole.putts}',
              key: const ValueKey('scorecard-putts-value'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Increase putts',
            visualDensity: VisualDensity.compact,
            color: const Color(0xFF4CAF50),
            icon: const Icon(Icons.add),
            onPressed: () =>
                ref.read(roundProvider.notifier).changePutts(holeIndex, 1),
          ),
        ],
      ),
    );
  }

  Widget _buildFairwayAndGirRow({required Hole hole, required int holeIndex}) {
    return Row(
      children: [
        // Fairway hit doesn't apply on par 3s, so skip it when par is 3.
        if (hole.par != 3) ...[
          Expanded(
            child: _StatToggleTile(
              label: 'Fairway',
              isActive: hole.fairwayHit == true,
              onTap: () =>
                  ref.read(roundProvider.notifier).toggleFairwayHit(holeIndex),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: _StatToggleTile(
            label: 'GIR',
            isActive: hole.greenInRegulation,
            onTap: () => ref
                .read(roundProvider.notifier)
                .toggleGreenInRegulation(holeIndex),
          ),
        ),
      ],
    );
  }

  Widget _buildHoleShotsCard({
    required int holeNumber,
    required List<Shot> holeShots,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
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
              'No shots logged on this hole yet. Tap Start Shot above to track distances.',
              style: TextStyle(fontSize: 13, color: Colors.white54),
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
                      onPressed: () => ref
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
      color: const Color(0xFF1C1C1C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isActive ? const Color(0xFF4CAF50) : const Color(0xFF2E2E2E),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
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
