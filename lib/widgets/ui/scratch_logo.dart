import 'package:flutter/material.dart';

/// Displays the transparent Scratch wordmark asset tinted to [color]
/// (defaulting to [ColorScheme.onSurface] so it adapts cleanly to dark & light modes).
class ScratchLogo extends StatelessWidget {
  final double height;
  final Color? color;
  final double opacity;
  final String semanticLabel;

  const ScratchLogo({
    super.key,
    this.height = 30,
    this.color,
    this.opacity = 1.0,
    this.semanticLabel = 'Scratch',
  });

  @override
  Widget build(BuildContext context) {
    final tint = (color ?? Theme.of(context).colorScheme.onSurface).withValues(
      alpha: opacity,
    );

    return Image.asset(
      'assets/images/scratch_logo.png',
      height: height,
      color: tint,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      semanticLabel: semanticLabel,
    );
  }
}
