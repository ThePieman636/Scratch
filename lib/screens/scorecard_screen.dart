import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/shot.dart';
import '../models/user_club.dart';
import '../providers/round_provider.dart';
import '../providers/user_clubs_provider.dart';
import '../services/location_service.dart';
import '../widgets/hole_map_view.dart';
import 'my_bag_screen.dart';
import 'summary_screen.dart';

enum _ScorecardViewMode { scorecard, map }

class ScorecardScreen extends ConsumerStatefulWidget {
  const ScorecardScreen({super.key});

  @override
  ConsumerState<ScorecardScreen> createState() => _ScorecardScreenState();
}

class _ScorecardScreenState extends ConsumerState<ScorecardScreen> {
  int currentHole = 0; // Which hole we're looking at. Stays in local UI State
  _ScorecardViewMode _viewMode = _ScorecardViewMode.scorecard;
  bool _isCapturingGps = false;
  String? _locationError;
  String? _lastShotMessage;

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
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<_ScorecardViewMode>(
                  segments: const [
                    ButtonSegment<_ScorecardViewMode>(
                      value: _ScorecardViewMode.scorecard,
                      icon: Icon(Icons.view_list),
                      label: Text('Scorecard'),
                    ),
                    ButtonSegment<_ScorecardViewMode>(
                      value: _ScorecardViewMode.map,
                      icon: Icon(Icons.satellite_alt),
                      label: Text('Map'),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _viewMode = selection.first;
                    });
                  },
                ),
              ),
            ),
            Expanded(
              child: _viewMode == _ScorecardViewMode.map
                  ? HoleMapView(
                      courseKey: round.courseKey,
                      holeNumber: hole.number,
                      holePar: hole.par,
                      holeYardage: hole.yardage,
                      totalHoles: round.holes.length,
                      fallbackLatitude: round.courseLatitude,
                      fallbackLongitude: round.courseLongitude,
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
                      bottomOverlay: _buildMapTrackShotBar(
                        colorScheme: colorScheme,
                        holeNumber: hole.number,
                        pendingShot: pendingShot,
                      ),
                    )
                  : Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Hole ${hole.number}',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              hole.yardage != null
                                  ? 'Par ${hole.par} • ${hole.yardage} yds'
                                  : 'Par ${hole.par}',
                              style: TextStyle(
                                fontSize: 20,
                                color: colorScheme.secondary,
                              ),
                            ),
                            const SizedBox(height: 32),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  iconSize: 40,
                                  icon: const Icon(Icons.remove_circle_outline),
                                  // ref.read + notifier: calls the method that changes state.
                                  // We use read here, not watch, because we're not displaying
                                  // anything here — we're just triggering an action on tap.
                                  onPressed: () => ref
                                      .read(roundProvider.notifier)
                                      .changeScore(holeIndex, -1),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: Text(
                                    '${hole.score}',
                                    style: const TextStyle(fontSize: 48),
                                  ),
                                ),
                                IconButton(
                                  iconSize: 40,
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => ref
                                      .read(roundProvider.notifier)
                                      .changeScore(holeIndex, 1),
                                ),
                              ],
                            ),
                            const SizedBox(height: 40),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  iconSize: 32,
                                  icon: const Icon(Icons.arrow_back_ios),
                                  onPressed: holeIndex > 0
                                      ? () => setState(() {
                                          currentHole = holeIndex - 1;
                                          _locationError = null;
                                          _lastShotMessage = null;
                                        })
                                      : null,
                                ),
                                Text(
                                  '${holeIndex + 1} / ${round.holes.length}',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: colorScheme.secondary,
                                  ),
                                ),
                                IconButton(
                                  iconSize: 32,
                                  icon: const Icon(Icons.arrow_forward_ios),
                                  onPressed: holeIndex < round.holes.length - 1
                                      ? () => setState(() {
                                          currentHole = holeIndex + 1;
                                          _locationError = null;
                                          _lastShotMessage = null;
                                        })
                                      : null,
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                // Fairway hit doesn't apply on par 3s, so skip it entirely
                                // when this hole's par is 3 — an `if` right inside a
                                // widget list is valid Dart: include the widget, or don't.
                                if (hole.par != 3)
                                  Column(
                                    children: [
                                      Text(
                                        'Fairway',
                                        style: TextStyle(
                                          color: colorScheme.secondary,
                                        ),
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          hole.fairwayHit == true
                                              ? Icons.check_circle
                                              : Icons.circle_outlined,
                                          color: hole.fairwayHit == true
                                              ? colorScheme.primary
                                              : colorScheme.secondary,
                                        ),
                                        onPressed: () => ref
                                            .read(roundProvider.notifier)
                                            .toggleFairwayHit(holeIndex),
                                      ),
                                    ],
                                  ),
                                Column(
                                  children: [
                                    Text(
                                      'GIR',
                                      style: TextStyle(
                                        color: colorScheme.secondary,
                                      ),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        hole.greenInRegulation
                                            ? Icons.check_circle
                                            : Icons.circle_outlined,
                                        color: hole.greenInRegulation
                                            ? colorScheme.primary
                                            : colorScheme.secondary,
                                      ),
                                      onPressed: () => ref
                                          .read(roundProvider.notifier)
                                          .toggleGreenInRegulation(holeIndex),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),
                            _buildTrackShotSection(
                              colorScheme: colorScheme,
                              holeNumber: hole.number,
                              pendingShot: pendingShot,
                              holeShots: holeShots,
                            ),
                            const SizedBox(height: 24),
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
                                  backgroundColor: colorScheme.primary,
                                  foregroundColor: colorScheme.onPrimary,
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapTrackShotBar({
    required ColorScheme colorScheme,
    required int holeNumber,
    required PendingShot? pendingShot,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xEB0A0A0A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2E)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pendingShot == null)
            Row(
              children: [
                const Icon(
                  Icons.my_location,
                  size: 18,
                  color: Color(0xFF4CAF50),
                ),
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
                          : Colors.white,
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
                      horizontal: 12,
                      vertical: 8,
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
                    'Tracking ${pendingShot.club} (Hole ${pendingShot.holeNumber})',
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
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel shot',
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 20,
                  ),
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
      ),
    );
  }

  Widget _buildTrackShotSection({
    required ColorScheme colorScheme,
    required int holeNumber,
    required PendingShot? pendingShot,
    required List<Shot> holeShots,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.my_location, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Track Shot',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const Spacer(),
              if (holeShots.isNotEmpty)
                Text(
                  '${holeShots.length} logged',
                  style: TextStyle(fontSize: 13, color: colorScheme.secondary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (pendingShot == null)
            OutlinedButton.icon(
              onPressed: _isCapturingGps
                  ? null
                  : () => _handleStartShot(holeNumber),
              icon: _isCapturingGps
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow),
              label: const Text('Start Shot'),
            )
          else ...[
            Text(
              pendingShot.holeNumber == holeNumber
                  ? 'Tracking ${pendingShot.club} — tap End Shot at your ball'
                  : 'Tracking ${pendingShot.club} on Hole ${pendingShot.holeNumber}',
              style: TextStyle(fontSize: 13, color: colorScheme.secondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isCapturingGps
                        ? null
                        : () => _handleEndShot(pendingShot),
                    icon: _isCapturingGps
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.flag),
                    label: const Text('End Shot'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _isCapturingGps
                      ? null
                      : () => ref.read(pendingShotProvider.notifier).clear(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
          if (_lastShotMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _lastShotMessage!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.primary,
              ),
            ),
          ],
          if (_locationError != null) ...[
            const SizedBox(height: 8),
            Text(
              _locationError!,
              style: TextStyle(fontSize: 13, color: colorScheme.error),
            ),
          ],
          if (holeShots.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: colorScheme.outline),
            const SizedBox(height: 8),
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
                        style: TextStyle(
                          fontSize: 14,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: colorScheme.secondary,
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
