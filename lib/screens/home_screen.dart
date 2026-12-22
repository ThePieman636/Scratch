import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/round_history_provider.dart';
import '../widgets/round_history_card.dart';
import '../widgets/ui/scratch_card.dart';
import '../widgets/ui/scratch_logo.dart';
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
      appBar: AppBar(title: const ScratchLogo(height: 28)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScratchCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Ready to tee off?',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Track your scores, fairways, greens, and GPS yardages.',
                      style: TextStyle(
                        fontSize: 14,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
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
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Text(
                    'Most Recent Round',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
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
              const SizedBox(height: 10),
              roundsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => ScratchCard(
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
