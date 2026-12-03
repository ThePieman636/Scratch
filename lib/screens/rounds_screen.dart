import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/round_history_provider.dart';
import '../widgets/round_history_card.dart';
import 'summary_screen.dart';

class RoundsScreen extends ConsumerWidget {
  const RoundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roundsAsync = ref.watch(roundHistoryProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Past Rounds',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: roundsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load saved rounds.',
                    style: TextStyle(color: colorScheme.error),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => ref.invalidate(roundHistoryProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            data: (rounds) => rounds.isEmpty
                ? EmptyRoundsState(colorScheme: colorScheme)
                : ListView.separated(
                    itemCount: rounds.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final round = rounds[index];
                      return RoundHistoryCard(
                        round: round,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => SummaryScreen(round: round),
                            ),
                          );
                        },
                        onDelete: round.id == null
                            ? null
                            : () async {
                                try {
                                  await ref
                                      .read(roundHistoryProvider.notifier)
                                      .deleteRound(round.id!);
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Text(
                                          'Failed to delete round.',
                                        ),
                                        backgroundColor: colorScheme.error,
                                      ),
                                    );
                                  }
                                }
                              },
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
