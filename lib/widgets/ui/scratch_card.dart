import 'package:flutter/material.dart';

/// Hairline-bordered Carbon & White surface card with optional tap ripple.
class ScratchCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final bool elevated;
  final VoidCallback? onTap;

  const ScratchCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 16,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1,
    this.elevated = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fill =
        backgroundColor ??
        (elevated ? colorScheme.surfaceContainerHigh : colorScheme.surface);
    final outline = borderColor ?? colorScheme.outline;
    final radius = BorderRadius.circular(borderRadius);

    return Material(
      color: fill,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: outline, width: borderWidth),
      ),
      child: onTap != null
          ? InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            )
          : Padding(padding: padding, child: child),
    );
  }
}
