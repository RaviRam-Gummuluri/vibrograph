import 'package:flutter/material.dart';

import 'student/student_home_screen.dart';
import 'ui/student_theme.dart';

void main() => runApp(const VibroGraphApp());

class VibroGraphApp extends StatelessWidget {
  const VibroGraphApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'VibroGraph',
    debugShowCheckedModeBanner: false,
    theme: studentTheme(),
    home: const StudentHomeScreen(),
  );
}
