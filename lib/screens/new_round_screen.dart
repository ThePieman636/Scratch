import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/round.dart';
import '../providers/round_provider.dart';
import 'scorecard_screen.dart';

class NewRoundScreen extends ConsumerStatefulWidget {
  const NewRoundScreen({super.key});

  @override
  ConsumerState<NewRoundScreen> createState() => _NewRoundScreenState();
}

class _NewRoundScreenState extends ConsumerState<NewRoundScreen> {
  final _formKey = GlobalKey<FormState>();
  final _courseNameController = TextEditingController();
  RoundLength _selectedLength = RoundLength.eighteen;

  @override
  void dispose() {
    _courseNameController.dispose();
    super.dispose();
  }

  void _startRound() {
    if (!_formKey.currentState!.validate()) return;

    ref
        .read(roundProvider.notifier)
        .startNewRound(
          courseName: _courseNameController.text.trim(),
          length: _selectedLength,
        );

    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ScorecardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Round'),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Course Name',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _courseNameController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _startRound(),
                  decoration: InputDecoration(
                    hintText: 'e.g. Pebble Beach',
                    filled: true,
                    fillColor: colorScheme.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colorScheme.outline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colorScheme.outline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a course name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  'Round Length',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<RoundLength>(
                  segments: const [
                    ButtonSegment<RoundLength>(
                      value: RoundLength.nine,
                      label: Text('9 Holes'),
                    ),
                    ButtonSegment<RoundLength>(
                      value: RoundLength.eighteen,
                      label: Text('18 Holes'),
                    ),
                  ],
                  selected: {_selectedLength},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _selectedLength = selection.first;
                    });
                  },
                ),
                const Spacer(),
                ElevatedButton(
                  onPressed: _startRound,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Start Round'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
