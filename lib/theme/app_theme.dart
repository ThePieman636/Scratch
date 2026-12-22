import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Tabular-figures font feature list for aligned yardages, scores, and stats.
const List<FontFeature> kTabularFigures = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// Semantic golf & glassmorphism tokens extending Material 3 [ThemeData].
@immutable
class ScratchColors extends ThemeExtension<ScratchColors> {
  final Color eagle;
  final Color birdie;
  final Color par;
  final Color bogey;
  final Color doubleBogeyPlus;
  final Color glassFill;
  final Color glassBorder;
  final Color pinFlag;
  final Color playerGps;

  const ScratchColors({
    required this.eagle,
    required this.birdie,
    required this.par,
    required this.bogey,
    required this.doubleBogeyPlus,
    required this.glassFill,
    required this.glassBorder,
    required this.pinFlag,
    required this.playerGps,
  });

  static const ScratchColors dark = ScratchColors(
    eagle: Color(0xFFE5B84B),
    birdie: Color(0xFF10B981),
    par: Color(0xFF8B929B),
    bogey: Color(0xFFF59E0B),
    doubleBogeyPlus: Color(0xFFEF4444),
    glassFill: Color(0xD9090B0E),
    glassBorder: Color(0x24FFFFFF),
    pinFlag: Color(0xFFEF4444),
    playerGps: Color(0xFF38BDF8),
  );

  static const ScratchColors light = ScratchColors(
    eagle: Color(0xFFB88A1E),
    birdie: Color(0xFF0D8A5E),
    par: Color(0xFF636972),
    bogey: Color(0xFFD97706),
    doubleBogeyPlus: Color(0xFFDC2626),
    glassFill: Color(0xD9090B0E),
    glassBorder: Color(0x24FFFFFF),
    pinFlag: Color(0xFFDC2626),
    playerGps: Color(0xFF0284C7),
  );

  static ScratchColors of(BuildContext context) {
    final ext = Theme.of(context).extension<ScratchColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Resolves the semantic color for a hole's score relative to par.
  Color colorForScoreToPar(int diff) {
    if (diff <= -2) return eagle;
    if (diff == -1) return birdie;
    if (diff == 0) return par;
    if (diff == 1) return bogey;
    return doubleBogeyPlus;
  }

  @override
  ScratchColors copyWith({
    Color? eagle,
    Color? birdie,
    Color? par,
    Color? bogey,
    Color? doubleBogeyPlus,
    Color? glassFill,
    Color? glassBorder,
    Color? pinFlag,
    Color? playerGps,
  }) {
    return ScratchColors(
      eagle: eagle ?? this.eagle,
      birdie: birdie ?? this.birdie,
      par: par ?? this.par,
      bogey: bogey ?? this.bogey,
      doubleBogeyPlus: doubleBogeyPlus ?? this.doubleBogeyPlus,
      glassFill: glassFill ?? this.glassFill,
      glassBorder: glassBorder ?? this.glassBorder,
      pinFlag: pinFlag ?? this.pinFlag,
      playerGps: playerGps ?? this.playerGps,
    );
  }

  @override
  ScratchColors lerp(covariant ThemeExtension<ScratchColors>? other, double t) {
    if (other is! ScratchColors) return this;
    return ScratchColors(
      eagle: Color.lerp(eagle, other.eagle, t)!,
      birdie: Color.lerp(birdie, other.birdie, t)!,
      par: Color.lerp(par, other.par, t)!,
      bogey: Color.lerp(bogey, other.bogey, t)!,
      doubleBogeyPlus: Color.lerp(doubleBogeyPlus, other.doubleBogeyPlus, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      pinFlag: Color.lerp(pinFlag, other.pinFlag, t)!,
      playerGps: Color.lerp(playerGps, other.playerGps, t)!,
    );
  }
}

/// Carbon & White Material 3 design system for Scratch.
class AppTheme {
  static const Color _darkScaffold = Color(0xFF060708);
  static const Color _darkSurface = Color(0xFF111315);
  static const Color _darkSurfaceHigh = Color(0xFF1A1D21);
  static const Color _darkSurfaceHighest = Color(0xFF22262C);
  static const Color _darkBorder = Color(0xFF24282E);
  static const Color _darkTextPrimary = Color(0xFFFFFFFF);
  static const Color _darkTextMuted = Color(0xFF8B929B);
  static const Color _darkPrimary = Color(0xFF10B981);
  static const Color _darkOnPrimary = Color(0xFF04150F);
  static const Color _darkSecondary = Color(0xFFE5B84B);
  static const Color _darkOnSecondary = Color(0xFF1A1304);
  static const Color _darkError = Color(0xFFEF4444);

  static const Color _lightScaffold = Color(0xFFF6F6F4);
  static const Color _lightSurface = Color(0xFFFFFFFF);
  static const Color _lightSurfaceHigh = Color(0xFFF0F0EC);
  static const Color _lightSurfaceHighest = Color(0xFFE6E6E0);
  static const Color _lightBorder = Color(0xFFDFDFDA);
  static const Color _lightTextPrimary = Color(0xFF0B0D0F);
  static const Color _lightTextMuted = Color(0xFF636972);
  static const Color _lightPrimary = Color(0xFF0D8A5E);
  static const Color _lightOnPrimary = Color(0xFFFFFFFF);
  static const Color _lightSecondary = Color(0xFFB88A1E);
  static const Color _lightOnSecondary = Color(0xFFFFFFFF);
  static const Color _lightError = Color(0xFFDC2626);

  static final ThemeData dark = _buildTheme(
    brightness: Brightness.dark,
    scaffoldBackground: _darkScaffold,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: _darkPrimary,
      onPrimary: _darkOnPrimary,
      primaryContainer: Color(0xFF0B3B2B),
      onPrimaryContainer: Color(0xFFA7F3D0),
      secondary: _darkSecondary,
      onSecondary: _darkOnSecondary,
      secondaryContainer: Color(0xFF3B2E0E),
      onSecondaryContainer: Color(0xFFFDE68A),
      tertiary: Color(0xFF38BDF8),
      onTertiary: Color(0xFF041824),
      tertiaryContainer: Color(0xFF0C3547),
      onTertiaryContainer: Color(0xFFBAE6FD),
      error: _darkError,
      onError: Colors.white,
      errorContainer: Color(0xFF451212),
      onErrorContainer: Color(0xFFFECACA),
      surface: _darkSurface,
      onSurface: _darkTextPrimary,
      surfaceDim: _darkScaffold,
      surfaceBright: _darkSurfaceHighest,
      surfaceContainerLowest: _darkScaffold,
      surfaceContainerLow: Color(0xFF0B0D0F),
      surfaceContainer: _darkSurface,
      surfaceContainerHigh: _darkSurfaceHigh,
      surfaceContainerHighest: _darkSurfaceHighest,
      onSurfaceVariant: _darkTextMuted,
      outline: _darkBorder,
      outlineVariant: Color(0xFF1B1E23),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFFF3F4F6),
      onInverseSurface: Color(0xFF0B0D0F),
      inversePrimary: _lightPrimary,
      surfaceTint: Colors.transparent,
    ),
    scratchColors: ScratchColors.dark,
  );

  static final ThemeData light = _buildTheme(
    brightness: Brightness.light,
    scaffoldBackground: _lightScaffold,
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      primary: _lightPrimary,
      onPrimary: _lightOnPrimary,
      primaryContainer: Color(0xFFD1FAE5),
      onPrimaryContainer: Color(0xFF064E3B),
      secondary: _lightSecondary,
      onSecondary: _lightOnSecondary,
      secondaryContainer: Color(0xFFFEF3C7),
      onSecondaryContainer: Color(0xFF451A03),
      tertiary: Color(0xFF0284C7),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFE0F2FE),
      onTertiaryContainer: Color(0xFF0C4A6E),
      error: _lightError,
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: _lightSurface,
      onSurface: _lightTextPrimary,
      surfaceDim: Color(0xFFECECE7),
      surfaceBright: _lightSurface,
      surfaceContainerLowest: _lightSurface,
      surfaceContainerLow: _lightScaffold,
      surfaceContainer: _lightSurface,
      surfaceContainerHigh: _lightSurfaceHigh,
      surfaceContainerHighest: _lightSurfaceHighest,
      onSurfaceVariant: _lightTextMuted,
      outline: _lightBorder,
      outlineVariant: Color(0xFFEAEAE5),
      shadow: Color(0x33000000),
      scrim: Color(0x66000000),
      inverseSurface: Color(0xFF111315),
      onInverseSurface: Colors.white,
      inversePrimary: _darkPrimary,
      surfaceTint: Colors.transparent,
    ),
    scratchColors: ScratchColors.light,
  );

  /// Applies tabular numerals to [style] so scores and yardages never jitter.
  static TextStyle tabular(TextStyle style) =>
      style.copyWith(fontFeatures: kTabularFigures);

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color scaffoldBackground,
    required ColorScheme colorScheme,
    required ScratchColors scratchColors,
  }) {
    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
    );

    final baseTextTheme =
        GoogleFonts.plusJakartaSansTextTheme(baseTheme.textTheme).apply(
          bodyColor: colorScheme.onSurface,
          displayColor: colorScheme.onSurface,
        );

    final textTheme = baseTextTheme.copyWith(
      headlineMedium: baseTextTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineSmall: baseTextTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleLarge: baseTextTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      titleSmall: baseTextTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );

    final primaryButtonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );

    return baseTheme.copyWith(
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[scratchColors],
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outline, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: colorScheme.primary.withValues(alpha: 0.16),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surface,
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.error, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surface,
        selectedColor: colorScheme.primary.withValues(alpha: 0.16),
        disabledColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        pressElevation: 0,
        checkmarkColor: colorScheme.primary,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: WidgetStateBorderSide.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return BorderSide(
            color: selected ? colorScheme.primary : colorScheme.outline,
            width: 1,
          );
        }),
        labelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.surfaceContainerHigh,
          disabledForegroundColor: colorScheme.onSurfaceVariant,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: primaryButtonShape,
          textStyle: textTheme.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.surfaceContainerHigh,
          disabledForegroundColor: colorScheme.onSurfaceVariant,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: primaryButtonShape,
          textStyle: textTheme.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: colorScheme.outline, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: primaryButtonShape,
          textStyle: textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colorScheme.primary.withValues(alpha: 0.16);
            }
            return colorScheme.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colorScheme.primary;
            }
            if (states.contains(WidgetState.disabled)) {
              return colorScheme.onSurfaceVariant.withValues(alpha: 0.45);
            }
            return colorScheme.onSurfaceVariant;
          }),
          iconColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colorScheme.primary;
            }
            return colorScheme.onSurfaceVariant;
          }),
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outline, width: 1),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          textStyle: WidgetStatePropertyAll(
            textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        modalBackgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
        dragHandleSize: const Size(40, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colorScheme.outline, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outline,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onSurface,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colorScheme.outline, width: 1),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
      ),
    );
  }
}
