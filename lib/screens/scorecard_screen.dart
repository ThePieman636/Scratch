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
    // ref.watchrebuilds this widget any time roundProvider's satate changes
    final round = ref.watch(roundProvider);
    final hole = round.holes[currentHole];

    return Scaffold(
      appBar: AppBar(title: Text(round.courseName)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Hole ${hole.number}',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: 8),
            Text(
              'Par ${hole.par}',
              style: TextStyle(fontSize: 20, color: Theme.of(context).colorScheme.secondary),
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
                      .changeScore(currentHole, -1),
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
                      .changeScore(currentHole, 1),
                ),
              ],
            ),
            const SizedBox(height: 48),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  iconSize: 32,
                  icon: const Icon(Icons.arrow_back_ios),
                  onPressed: currentHole > 0
                      ? () => setState(() => currentHole--)
                      : null,
                ),
                IconButton(
                  iconSize: 32,
                  icon: const Icon(Icons.arrow_forward_ios),
                  onPressed: currentHole < round.holes.length - 1
                      ? () => setState(() => currentHole++)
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
                      Text('Fairway', style: TextStyle(color: Theme.of(context).colorScheme.secondary)),
                      IconButton(
                        icon: Icon(
                          hole.fairwayHit ? Icons.check_circle : Icons.circle_outlined,
                          color: hole.fairwayHit
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.secondary,
                        ),
                        onPressed: () => ref.read(roundProvider.notifier).toggleFairwayHit(currentHole),
                      ),
                    ],
                  ),
                Column(
                  children: [
                    Text('GIR', style: TextStyle(color: Theme.of(context).colorScheme.secondary)),
                    IconButton(
                      icon: Icon(
                        hole.greenInRegulation ? Icons.check_circle : Icons.circle_outlined,
                        color: hole.greenInRegulation
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.secondary,
                      ),
                      onPressed: () => ref.read(roundProvider.notifier).toggleGreenInRegulation(currentHole),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const SummaryScreen(),
                  ),
                );
              },
              child: const Text('End Round'),
            ),
          ],
        ),
      ),
    );
  }
}
