import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/round_provider.dart';


class SummaryScreen extends ConsumerWidget {
  const SummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final round = ref.watch(roundProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Round Summary')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header row
          const Row(
            children: [
              Expanded(child: Text('Hole', style: TextStyle(fontWeight: FontWeight.bold))),
              Expanded(child: Text('Par', style: TextStyle(fontWeight: FontWeight.bold))),
              Expanded(child: Text('Score', style: TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
          const Divider(),
          // One row per hole, built from the list automatically
          ...round.holes.map((hole) => Row(
                children: [
                  Expanded(child: Text('${hole.number}')),
                  Expanded(child: Text('${hole.par}')),
                  Expanded(child: Text('${hole.score}')),
                ],
              )),
          const Divider(thickness: 2),
          const SizedBox(height: 16),
          Text('Front 9: ${round.frontNineTotal}', style: const TextStyle(fontSize: 18)),
          Text('Back 9: ${round.backNineTotal}', style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 8),
          Text(
            'Total: ${round.totalScore}',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}