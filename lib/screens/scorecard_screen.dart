import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/round_provider.dart';
import 'summary_screen.dart';

class ScorecardScreen extends ConsumerStatefulWidget {
  const ScorecardScreen({super.key});

  @override
  ConsumerState<ScorecardScreen> createState() => _ScorecardScreenState();
}

class _ScorecardScreenState extends ConsumerState<ScorecardScreen> {
  int currentHole = 0; // Which hole we're looking at. Stays in local UI State

  @override
  Widget build(BuildContext context) {
    // ref.watch rebuilds this widget any time roundProvider's state changes
    final round = ref.watch(roundProvider);
    final holeIndex = currentHole.clamp(0, round.holes.length - 1);
    final hole = round.holes[holeIndex];
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(round.courseName),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Hole ${hole.number}',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  hole.yardage != null
                      ? 'Par ${hole.par} • ${hole.yardage} yds'
                      : 'Par ${hole.par}',
                  style: TextStyle(fontSize: 20, color: colorScheme.secondary),
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      iconSize: 40,
                      icon: const Icon(Icons.remove_circle_outline),
                      // ref.read + notifier: calls the method that changes state.
                      // We use read here, not watch, because we're not displaying
                      // anything here — we're just triggering an action on tap.
                      onPressed: () => ref
                          .read(roundProvider.notifier)
                          .changeScore(holeIndex, -1),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        '${hole.score}',
                        style: const TextStyle(fontSize: 48),
                      ),
                    ),
                    IconButton(
                      iconSize: 40,
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () => ref
                          .read(roundProvider.notifier)
                          .changeScore(holeIndex, 1),
                    ),
                  ],
                ),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.arrow_back_ios),
                      onPressed: holeIndex > 0
                          ? () => setState(() => currentHole = holeIndex - 1)
                          : null,
                    ),
                    Text(
                      '${holeIndex + 1} / ${round.holes.length}',
                      style: TextStyle(
                        fontSize: 16,
                        color: colorScheme.secondary,
                      ),
                    ),
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.arrow_forward_ios),
                      onPressed: holeIndex < round.holes.length - 1
                          ? () => setState(() => currentHole = holeIndex + 1)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Fairway hit doesn't apply on par 3s, so skip it entirely
                    // when this hole's par is 3 — an `if` right inside a
                    // widget list is valid Dart: include the widget, or don't.
                    if (hole.par != 3)
                      Column(
                        children: [
                          Text(
                            'Fairway',
                            style: TextStyle(color: colorScheme.secondary),
                          ),
                          IconButton(
                            icon: Icon(
                              hole.fairwayHit == true
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              color: hole.fairwayHit == true
                                  ? colorScheme.primary
                                  : colorScheme.secondary,
                            ),
                            onPressed: () => ref
                                .read(roundProvider.notifier)
                                .toggleFairwayHit(holeIndex),
                          ),
                        ],
                      ),
                    Column(
                      children: [
                        Text(
                          'GIR',
                          style: TextStyle(color: colorScheme.secondary),
                        ),
                        IconButton(
                          icon: Icon(
                            hole.greenInRegulation
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: hole.greenInRegulation
                                ? colorScheme.primary
                                : colorScheme.secondary,
                          ),
                          onPressed: () => ref
                              .read(roundProvider.notifier)
                              .toggleGreenInRegulation(holeIndex),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SummaryScreen(),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Finish Round'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
