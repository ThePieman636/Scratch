import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Traditional golf scorecard notation badge:
/// - Eagle or better (<= -2): double circle in champagne gold
/// - Birdie (-1): single circle in fairway emerald
/// - Par (0): clean unbordered numeral
/// - Bogey (+1): single square in amber
/// - Double bogey+ (>= +2): double square in crimson
class ScoreBadge extends StatelessWidget {
  final int score;
  final int par;
  final double size;
  final double fontSize;

  const ScoreBadge({
    super.key,
    required this.score,
    required this.par,
    this.size = 30,
    this.fontSize = 14,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);

    if (score <= 0) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Text(
            '—',
            style: AppTheme.tabular(
              TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final diff = score - par;
    final accent = scratchColors.colorForScoreToPar(diff);
    final textStyle = AppTheme.tabular(
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        height: 1.0,
        color: diff == 0 ? colorScheme.onSurface : accent,
      ),
    );

    if (diff == 0) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(child: Text('$score', style: textStyle)),
      );
    }

    final isUnderPar = diff < 0;
    final isDouble = diff <= -2 || diff >= 2;
    final shape = isUnderPar ? BoxShape.circle : BoxShape.rectangle;
    final borderRadius = isUnderPar ? null : BorderRadius.circular(4);
    final innerBorderRadius = isUnderPar ? null : BorderRadius.circular(2.5);

    Widget innerContent = Center(child: Text('$score', style: textStyle));

    if (isDouble) {
      innerContent = Container(
        margin: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: innerBorderRadius,
          border: Border.all(color: accent, width: 1.25),
        ),
        child: innerContent,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: borderRadius,
        color: accent.withValues(alpha: 0.14),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: innerContent,
    );
  }
}
