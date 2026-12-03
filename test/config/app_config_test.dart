import 'package:flutter_test/flutter_test.dart';
import 'package:scratch/config/app_config.dart';

void main() {
  group('AppConfig.resolveValue', () {
    test('prefers non-empty dart-define value over dotenv fallback', () {
      final result = AppConfig.resolveValue(
        'https://defined.supabase.co',
        'SUPABASE_URL',
        envOverrides: {'SUPABASE_URL': 'https://dotenv.supabase.co'},
      );

      expect(result, 'https://defined.supabase.co');
    });

    test(
      'falls back to dotenv value when dart-define is empty or whitespace',
      () {
        final result = AppConfig.resolveValue(
          '   ',
          'SUPABASE_PUBLISHABLE_KEY',
          envOverrides: {'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_local'},
        );

        expect(result, 'sb_publishable_local');
      },
    );

    test('returns empty string when neither source is populated', () {
      final result = AppConfig.resolveValue(
        '',
        'Scratch_Course_API_Key',
        envOverrides: const {},
      );

      expect(result, isEmpty);
    });
  });
}
