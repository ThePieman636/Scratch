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
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal, // 18 holes won't fit one screen width
              child: Table(
                border: TableBorder.all(color: Theme.of(context).colorScheme.outline),
                defaultColumnWidth: const FixedColumnWidth(48),
                children: [
                  _buildRow(context, 'Hole', round.holes.map((h) => '${h.number}').toList(), isHeader: true),
                  _buildRow(context, 'Par', round.holes.map((h) => '${h.par}').toList()),
                  _buildRow(context, 'Score', round.holes.map((h) => '${h.score}').toList()),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Front 9: ${round.frontNineTotal}',
              style: TextStyle(fontSize: 18, color: Theme.of(context).colorScheme.onSurface),
            ),
            Text(
              'Back 9: ${round.backNineTotal}',
              style: TextStyle(fontSize: 18, color: Theme.of(context).colorScheme.onSurface),
            ),
            const SizedBox(height: 16),
            Text(
              'Total: ${round.totalScore}',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // One row = one label cell + one cell per hole. Building it as a function
  // avoids repeating the same row-construction code three times.
  TableRow _buildRow(BuildContext context, String label, List<String> values, {bool isHeader = false}) {
    final style = TextStyle(
  fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
  color: isHeader ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface,
    );
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(label, style: style),
        ),
        ...values.map((v) => Padding(
              padding: const EdgeInsets.all(8),
              child: Center(child: Text(v, style: style)),
            )),
      ],
    );
  }
}