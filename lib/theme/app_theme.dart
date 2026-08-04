import 'package:flutter/material.dart';

// Mirrors the old theme.ts color tokens, split into light/dark ThemeData.
class AppTheme {
  static final light = ThemeData(
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF5F5F0), // background
    colorScheme: const ColorScheme.light(
      primary: Color(0xFF2E7D32),      // accent
      onPrimary: Colors.white,
      surface: Color(0xFFFFFFFF),      // surface
      onSurface: Color(0xFF1A1A1A),    // textPrimary
      secondary: Color(0xFF888888),    // textSecondary
      outline: Color(0xFFE0E0D8),      // border
      error: Color(0xFFC62828),        // dangerText
    ),
  );

  static final dark = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF0A0A0A), // background
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFF4CAF50),      // accent
      onPrimary: Colors.black,
      surface: Color(0xFF1A1A1A),      // surface
      onSurface: Color(0xFFFFFFFF),    // textPrimary
      secondary: Color(0xFF888888),    // textSecondary
      outline: Color(0xFF2A2A2A),      // border
      error: Color(0xFFEF5350),        // dangerText
    ),
  );
}