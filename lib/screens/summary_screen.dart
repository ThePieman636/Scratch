import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/round.dart';
import '../providers/round_history_provider.dart';
import '../providers/round_provider.dart';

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
    final fairwayEligibleHoles = displayRound.holes
        .where((h) => h.par != 3)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Round Summary'),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayRound.courseName,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDate(displayRound.datePlayed),
                        style: TextStyle(
                          fontSize: 14,
                          color: colorScheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SingleChildScrollView(
                        scrollDirection: Axis
                            .horizontal, // 18 holes won't fit one screen width
                        child: Table(
                          border: TableBorder.all(color: colorScheme.outline),
                          defaultColumnWidth: const FixedColumnWidth(48),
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
                            ),
                            _buildRow(
                              context,
                              'Score',
                              displayRound.holes
                                  .map((h) => '${h.score}')
                                  .toList(),
                            ),
                            _buildBoolRow(
                              context,
                              'Fairway',
                              displayRound.holes
                                  .map((h) => h.par == 3 ? null : h.fairwayHit)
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
                      const SizedBox(height: 16),
                      Text(
                        'Front 9: ${displayRound.frontNineTotal}',
                        style: TextStyle(
                          fontSize: 18,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (displayRound.holes.length > 9)
                        Text(
                          'Back 9: ${displayRound.backNineTotal}',
                          style: TextStyle(
                            fontSize: 18,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      const SizedBox(height: 16),
                      Text(
                        'Total: ${displayRound.totalScore} (${_formatScoreToPar(displayRound.scoreToPar)})',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Fairways Hit: ${displayRound.fairwaysHit}/$fairwayEligibleHoles',
                        style: TextStyle(
                          fontSize: 16,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        'GIR: ${displayRound.greensInRegulation}/${displayRound.holes.length}',
                        style: TextStyle(
                          fontSize: 16,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (displayRound.shots.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          'Shots Tracked (${displayRound.shots.length})',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...displayRound.shots.map((shot) {
                          final clubLabel = shot.club ?? 'Shot';
                          final distanceLabel = shot.distanceYards != null
                              ? '${shot.distanceYards} yds'
                              : '—';
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              'Hole ${shot.holeNumber} • #${shot.shotNumber} $clubLabel — $distanceLabel',
                              style: TextStyle(
                                fontSize: 14,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
              if (!isReadOnly) ...[
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _isSaving
                      ? null
                      : () => _saveAndDone(displayRound),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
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
  }) {
    final style = TextStyle(
      fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
      color: isHeader
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurface,
    );
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(label, style: style),
        ),
        ...values.map(
          (v) => Padding(
            padding: const EdgeInsets.all(8),
            child: Center(child: Text(v, style: style)),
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
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            label,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
        ...values.map(
          (v) => Padding(
            padding: const EdgeInsets.all(8),
            child: Center(
              child: v == null
                  ? const Text('—')
                  : Icon(
                      v ? Icons.check : Icons.close,
                      color: v
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.secondary,
                      size: 18,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
