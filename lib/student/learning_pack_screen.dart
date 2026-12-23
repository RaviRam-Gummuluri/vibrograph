import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../catalog/catalog_models.dart';
import '../ui/student_widgets.dart';

class LearningPackScreen extends StatefulWidget {
  const LearningPackScreen({
    required this.entries,
    required this.initial,
    required this.recognize,
    super.key,
  });
  final List<CatalogEntry> entries;
  final LearningPackSelection? initial;
  final Future<String?> Function() recognize;

  @override
  State<LearningPackScreen> createState() => _LearningPackScreenState();
}

class _LearningPackScreenState extends State<LearningPackScreen> {
  late final _grades = availableGrades(widget.entries);
  late String _grade = widget.initial?.grade ?? _grades.first;
  late Set<String> _subjects = widget.initial?.subjects.toSet() ?? {};
  bool _listening = false;
  String? _notice;

  List<String> get _availableSubjects => availableSubjects(
    widget.entries.where((entry) => entry.grades.contains(_grade)),
  );

  void _selectGrade(String grade) {
    _grade = grade;
    _subjects = _subjects.intersection(_availableSubjects.toSet());
  }

  Future<void> _listen() async {
    setState(() => _listening = true);
    try {
      final answer = await widget.recognize();
      if (answer == null || !mounted) return;
      final spoken = answer.toLowerCase();
      final namedGrade = _grades
          .where((grade) => RegExp('\\b$grade\\b').hasMatch(spoken))
          .firstOrNull;
      setState(() {
        if (namedGrade != null) _selectGrade(namedGrade);
        final recognized = _availableSubjects
            .where((subject) => spoken.contains(subject.toLowerCase()))
            .toSet();
        if (recognized.isNotEmpty) _subjects = recognized;
        _notice = recognized.isEmpty
            ? 'Choose the subjects you want to download.'
            : null;
      });
    } on PlatformException {
      if (mounted)
        setState(() => _notice = 'Voice input is unavailable. Choose below.');
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection = (grade: _grade, subjects: _subjects.toList()..sort());
    final count = widget.entries
        .where((entry) => entry.matchesPack(selection))
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('VibroGraph')),
      bottomNavigationBar: BottomAction(
        child: FilledButton.icon(
          onPressed: count == 0
              ? null
              : () => Navigator.pop(context, selection),
          icon: const Icon(Icons.download),
          label: Text('Download $count ${count == 1 ? 'diagram' : 'diagrams'}'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Set up your classes',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose your subjects and download diagrams for offline touch learning.',
                ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _listening ? null : _listen,
                  icon: const Icon(Icons.mic_none),
                  label: Text(_listening ? 'Listening…' : 'Speak your setup'),
                ),
                if (_notice != null) Text(_notice!),
                const SizedBox(height: 28),
                Text(
                  'Select your class',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final grade in _grades)
                        SizedBox(
                          width: constraints.maxWidth < 300
                              ? constraints.maxWidth
                              : (constraints.maxWidth - 12) / 2,
                          child: SelectionTile(
                            title: 'Class $grade',
                            selected: _grade == grade,
                            onTap: () => setState(() => _selectGrade(grade)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Select subjects',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final subject in _availableSubjects) ...[
                  SelectionTile(
                    title: subject,
                    subtitle:
                        '${widget.entries.where((item) => item.grades.contains(_grade) && item.subject == subject).length} diagrams',
                    selected: _subjects.contains(subject),
                    onTap: () => setState(() {
                      if (!_subjects.remove(subject)) _subjects.add(subject);
                    }),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
