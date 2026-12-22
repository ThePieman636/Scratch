import 'package:flutter/material.dart';

import '../models/round.dart';
import '../theme/app_theme.dart';
import 'ui/scratch_card.dart';
import 'ui/scratch_logo.dart';

class EmptyRoundsState extends StatelessWidget {
  final ColorScheme colorScheme;
  final String? message;

  const EmptyRoundsState({super.key, required this.colorScheme, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ScratchCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ScratchLogo(height: 40, opacity: 0.14),
            const SizedBox(height: 18),
            Text(
              'No rounds yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message ??
                  'Start your first round to see your scorecard history and stats here.',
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
    );
  }
}

class RoundHistoryCard extends StatelessWidget {
  final Round round;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const RoundHistoryCard({
    super.key,
    required this.round,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final holeLabel = round.length == RoundLength.nine ? '9 holes' : '18 holes';
    final scoreColor = round.scoreToPar < 0
        ? scratchColors.birdie
        : round.scoreToPar == 0
        ? colorScheme.onSurfaceVariant
        : scratchColors.bogey;

    return ScratchCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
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
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatDate(round.datePlayed)} • $holeLabel',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${round.totalScore}',
                style: AppTheme.tabular(
                  TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: scoreColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: scoreColor.withValues(alpha: 0.35)),
                ),
                child: Text(
                  _formatScoreToPar(round.scoreToPar),
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scoreColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (onDelete != null) ...[
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              tooltip: 'Delete round',
              onPressed: onDelete,
            ),
          ] else ...[
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
          ],
        ],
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
}
