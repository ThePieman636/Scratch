import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/scorecard_screen.dart';

void main() {
  runApp(
    const ProviderScope(
      child: MyApp(),
    ), // Wraps the whole app so providers can work anywhere.
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scratch',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.green, useMaterial3: true),
      home: const ScorecardScreen(),
    );
  }
}
