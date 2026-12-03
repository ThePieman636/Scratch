import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/round_history_provider.dart';
import '../widgets/round_history_card.dart';
import 'new_round_screen.dart';
import 'summary_screen.dart';

class HomeScreen extends ConsumerWidget {
  final VoidCallback? onViewAllRounds;

  const HomeScreen({super.key, this.onViewAllRounds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roundsAsync = ref.watch(roundHistoryProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Scratch',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ready to tee off?',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Track your scores, fairways, and greens.',
                style: TextStyle(fontSize: 14, color: colorScheme.secondary),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const NewRoundScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.golf_course),
                label: const Text('Start New Round'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Text(
                    'Most Recent Round',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const Spacer(),
                  if (onViewAllRounds != null &&
                      (roundsAsync.value?.isNotEmpty ?? false))
                    TextButton(
                      onPressed: onViewAllRounds,
                      child: const Text('View All'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              roundsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                ),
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
                data: (rounds) {
                  if (rounds.isEmpty) {
                    return EmptyRoundsState(colorScheme: colorScheme);
                  }
                  final latestRound = rounds.first;
                  return RoundHistoryCard(
                    round: latestRound,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              SummaryScreen(round: latestRound),
                        ),
                      );
                    },
                    onDelete: latestRound.id == null
                        ? null
                        : () async {
                            try {
                              await ref
                                  .read(roundHistoryProvider.notifier)
                                  .deleteRound(latestRound.id!);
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
            ],
          ),
        ),
      ),
    );
  }
}
