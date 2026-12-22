import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/hole.dart';
import '../models/round.dart';
import '../providers/round_history_provider.dart';
import '../providers/round_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui/score_badge.dart';
import '../widgets/ui/scratch_card.dart';
import '../widgets/ui/scratch_logo.dart';

class SummaryScreen extends ConsumerStatefulWidget {
  final Round? round;

  const SummaryScreen({super.key, this.round});

  @override
  ConsumerState<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends ConsumerState<SummaryScreen> {
  bool _isSaving = false;

  Future<void> _saveAndDone(Round displayRound) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await ref.read(roundHistoryProvider.notifier).addRound(displayRound);
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to save round. Please try again.'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReadOnly = widget.round != null;
    final Round displayRound = widget.round ?? ref.watch(roundProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final fairwayEligibleHoles = displayRound.holes
        .where((h) => h.par != 3)
        .length;
    final totalColor = displayRound.scoreToPar < 0
        ? scratchColors.birdie
        : displayRound.scoreToPar == 0
        ? colorScheme.onSurface
        : scratchColors.bogey;

    return Scaffold(
      appBar: AppBar(title: const Text('Round Summary')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Branded scorecard header
                      ScratchCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const ScratchLogo(height: 22),
                            const SizedBox(height: 14),
                            Text(
                              displayRound.courseName,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatDate(displayRound.datePlayed),
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Total: ${displayRound.totalScore} (${_formatScoreToPar(displayRound.scoreToPar)})',
                              style: AppTheme.tabular(
                                TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: totalColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Hole-by-hole scorecard table with ScoreBadge notation
                      ScratchCard(
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          scrollDirection: Axis
                              .horizontal, // 18 holes won't fit one screen width
                          child: Table(
                            border: TableBorder.symmetric(
                              inside: BorderSide(
                                color: colorScheme.outline,
                                width: 1,
                              ),
                            ),
                            defaultColumnWidth: const FixedColumnWidth(48),
                            columnWidths: const {0: FixedColumnWidth(72)},
                            defaultVerticalAlignment:
                                TableCellVerticalAlignment.middle,
                            children: [
                              _buildRow(
                                context,
                                'Hole',
                                displayRound.holes
                                    .map((h) => '${h.number}')
                                    .toList(),
                                isHeader: true,
                              ),
                              _buildRow(
                                context,
                                'Par',
                                displayRound.holes
                                    .map((h) => '${h.par}')
                                    .toList(),
                                muted: true,
                              ),
                              _buildScoreRow(context, displayRound.holes),
                              _buildBoolRow(
                                context,
                                'Fairway',
                                displayRound.holes
                                    .map(
                                      (h) => h.par == 3 ? null : h.fairwayHit,
                                    )
                                    .toList(),
                              ),
                              _buildBoolRow(
                                context,
                                'GIR',
                                displayRound.holes
                                    .map((h) => h.greenInRegulation)
                                    .toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Splits & Key Round Stats
                      ScratchCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 24,
                              runSpacing: 8,
                              children: [
                                Text(
                                  'Front 9: ${displayRound.frontNineTotal}',
                                  style: AppTheme.tabular(
                                    TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                if (displayRound.holes.length > 9)
                                  Text(
                                    'Back 9: ${displayRound.backNineTotal}',
                                    style: AppTheme.tabular(
                                      TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(),
                            ),
                            Text(
                              'Fairways Hit: ${displayRound.fairwaysHit}/$fairwayEligibleHoles',
                              style: AppTheme.tabular(
                                TextStyle(
                                  fontSize: 15,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'GIR: ${displayRound.greensInRegulation}/${displayRound.holes.length}',
                              style: AppTheme.tabular(
                                TextStyle(
                                  fontSize: 15,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (displayRound.shots.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        ScratchCard(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Shots Tracked (${displayRound.shots.length})',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 10),
                              ...displayRound.shots.map((shot) {
                                final clubLabel = shot.club ?? 'Shot';
                                final distanceLabel = shot.distanceYards != null
                                    ? '${shot.distanceYards} yds'
                                    : '—';
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    'Hole ${shot.holeNumber} • #${shot.shotNumber} $clubLabel — $distanceLabel',
                                    style: AppTheme.tabular(
                                      TextStyle(
                                        fontSize: 14,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (!isReadOnly) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _isSaving
                      ? null
                      : () => _saveAndDone(displayRound),
                  child: _isSaving
                      ? SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Text('Save & Done'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _formatScoreToPar(int scoreToPar) {
    if (scoreToPar == 0) return 'E';
    return scoreToPar > 0 ? '+$scoreToPar' : '$scoreToPar';
  }

  // One row = one label cell + one cell per hole. Building it as a function
  // avoids repeating the same row-construction code three times.
  TableRow _buildRow(
    BuildContext context,
    String label,
    List<String> values, {
    bool isHeader = false,
    bool muted = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = AppTheme.tabular(
      TextStyle(
        fontSize: 13,
        fontWeight: isHeader ? FontWeight.w700 : FontWeight.w500,
        color: isHeader
            ? colorScheme.primary
            : muted
            ? colorScheme.onSurfaceVariant
            : colorScheme.onSurface,
      ),
    );
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(label, style: style),
        ),
        ...values.map(
          (v) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Center(child: Text(v, style: style)),
          ),
        ),
      ],
    );
  }

  TableRow _buildScoreRow(BuildContext context, List<Hole> holes) {
    final colorScheme = Theme.of(context).colorScheme;
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(
            'Score',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        ...holes.map(
          (hole) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Center(
              child: ScoreBadge(
                score: hole.score,
                par: hole.par,
                size: 28,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }

  TableRow _buildBoolRow(
    BuildContext context,
    String label,
    List<bool?> values,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
          ),
        ),
        ...values.map(
          (v) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Center(
              child: v == null
                  ? Text(
                      '—',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    )
                  : Icon(
                      v ? Icons.check : Icons.close,
                      color: v
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                      size: 16,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
