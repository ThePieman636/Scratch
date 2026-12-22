import 'dart:ui';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Frosted dark-glass container using a real [BackdropFilter] blur,
/// translucent `#090B0E` fill, and crisp 1px white 14% border for map HUD controls.
class GlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? fillColor;
  final Color? borderColor;
  final double borderWidth;
  final double blurSigma;
  final VoidCallback? onTap;
  final List<BoxShadow>? boxShadow;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.padding,
    this.fillColor,
    this.borderColor,
    this.borderWidth = 1.0,
    this.blurSigma = 14.0,
    this.onTap,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final scratchColors = ScratchColors.of(context);
    final effectiveFill = fillColor ?? scratchColors.glassFill;
    final effectiveBorder = borderColor ?? scratchColors.glassBorder;
    final resolvedRadius = borderRadius.resolve(Directionality.of(context));

    Widget content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: resolvedRadius,
          onTap: onTap,
          child: content,
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: resolvedRadius,
        boxShadow:
            boxShadow ??
            const [
              BoxShadow(
                color: Color(0x73000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: resolvedRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: effectiveFill,
              borderRadius: resolvedRadius,
              border: Border.all(color: effectiveBorder, width: borderWidth),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}
