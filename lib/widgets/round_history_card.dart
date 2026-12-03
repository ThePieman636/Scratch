import 'package:flutter/material.dart';
import '../models/round.dart';

class EmptyRoundsState extends StatelessWidget {
  final ColorScheme colorScheme;
  final String? message;

  const EmptyRoundsState({super.key, required this.colorScheme, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sports_golf, size: 56, color: colorScheme.secondary),
            const SizedBox(height: 16),
            Text(
              'No rounds yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message ??
                  'Start your first round to see your scorecard history and stats here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colorScheme.secondary),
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
    final holeLabel = round.length == RoundLength.nine ? '9 holes' : '18 holes';

    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      round.courseName,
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
                        color: colorScheme.secondary,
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
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    _formatScoreToPar(round.scoreToPar),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: round.scoreToPar <= 0
                          ? colorScheme.primary
                          : colorScheme.secondary,
                    ),
                  ),
                ],
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    color: colorScheme.secondary,
                  ),
                  tooltip: 'Delete round',
                  onPressed: onDelete,
                ),
              ] else ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: colorScheme.secondary),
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
}
