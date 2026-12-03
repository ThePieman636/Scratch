import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  static const String _definedSupabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
  );
  static const String _definedSupabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const String _definedSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );
  static const String _definedCourseApiKey = String.fromEnvironment(
    'Scratch_Course_API_Key',
  );

  static bool get hasSupabaseDartDefines =>
      _definedSupabaseUrl.trim().isNotEmpty &&
      (_definedSupabasePublishableKey.trim().isNotEmpty ||
          _definedSupabaseAnonKey.trim().isNotEmpty);

  /// Loads `.env` when needed and swallows missing-asset errors so web builds
  /// deployed to static hosts like GitHub Pages (which do not serve dotfiles)
  /// never crash on startup.
  static Future<void> loadEnv() async {
    if (kIsWeb && hasSupabaseDartDefines) return;
    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {
      // Missing `.env` is expected when configuration comes from --dart-define.
    }
  }

  static String resolveValue(
    String definedValue,
    String envKey, {
    Map<String, String>? envOverrides,
  }) {
    final defined = definedValue.trim();
    if (defined.isNotEmpty) return defined;

    final source = envOverrides ?? (dotenv.isInitialized ? dotenv.env : null);
    return source?[envKey]?.trim() ?? '';
  }

  static String get supabaseUrl =>
      resolveValue(_definedSupabaseUrl, 'SUPABASE_URL');

  static String get supabasePublishableKey {
    final publishable = resolveValue(
      _definedSupabasePublishableKey,
      'SUPABASE_PUBLISHABLE_KEY',
    );
    if (publishable.isNotEmpty) return publishable;
    return resolveValue(_definedSupabaseAnonKey, 'SUPABASE_ANON_KEY');
  }

  static String? get courseApiKey {
    final key = resolveValue(_definedCourseApiKey, 'Scratch_Course_API_Key');
    return key.isEmpty ? null : key;
  }
}
