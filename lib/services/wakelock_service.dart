import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Injectable wrapper around screen wakelock functionality so active-round
/// screens can keep the display awake without hitting platform channels in
/// offline tests.
abstract class WakelockService {
  const WakelockService();

  Future<void> enable();
  Future<void> disable();
}

/// Production [WakelockService] backed by `package:wakelock_plus`.
class WakelockPlusService extends WakelockService {
  const WakelockPlusService();

  @override
  Future<void> enable() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {
      // Ignore missing platform channel implementations (e.g., headless tests).
    }
  }

  @override
  Future<void> disable() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Ignore missing platform channel implementations (e.g., headless tests).
    }
  }
}

final wakelockServiceProvider = Provider<WakelockService>((ref) {
  return const WakelockPlusService();
});
