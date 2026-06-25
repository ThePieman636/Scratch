import 'package:flutter/material.dart';
import 'course_map_screen.dart'; // 👈 Imports the map UI screen into the launcher

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scratch Golf App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.green,
        useMaterial3: true,
      ),
      home: const CourseMapScreen(), // 👈 Sets your golf map as the starting screen
    );
  }
}
