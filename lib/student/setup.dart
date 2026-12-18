import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'catalog.dart';
import 'design.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    required this.initial,
    required this.say,
    required this.setSpeed,
    required this.listen,
    super.key,
  });
  final StudentProfile? initial;
  final Future<void> Function(String) say;
  final Future<void> Function(double) setSpeed;
  final Future<String?> Function() listen;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial?.name,
  );
  late double _speed = widget.initial?.speed ?? 0.45;
  bool _listening = false;
  String? _notice;

  Future<void> _listen() async {
    if (_listening) return;
    setState(() => _listening = true);
    try {
      final answer = await widget.listen();
      if (mounted && answer != null) _name.text = answer;
    } on PlatformException {
      if (mounted)
        setState(
          () => _notice = 'Voice input is unavailable. Type your name instead.',
        );
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('VibroGraph'),
      leading: const BackButton(),
    ),
    bottomNavigationBar: BottomAction(
      child: FilledButton.icon(
        onPressed: () =>
            Navigator.pop(context, (name: _name.text.trim(), speed: _speed)),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('Next: Class and subjects'),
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
                'Welcome, let’s get started',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 8),
              const Text('Set up how you want VibroGraph to speak to you.'),
              const SizedBox(height: 32),
              Text(
                'What should we call you?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _listening ? null : _listen,
                icon: const Icon(Icons.mic_none),
                label: Text(_listening ? 'Listening…' : 'Tap to say your name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                maxLength: 40,
                decoration: const InputDecoration(labelText: 'Name (optional)'),
              ),
              if (_notice != null) Text(_notice!),
              const SizedBox(height: 20),
              Text(
                'Spoken language',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const StatusPill(
                'English · Selected',
                icon: Icons.check_circle_outline,
                success: true,
              ),
              const SizedBox(height: 28),
              Text(
                'Voice and vibration check',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      setState(
                        () => _speed = _speed < 0.4
                            ? 0.45
                            : _speed < 0.55
                            ? 0.6
                            : 0.3,
                      );
                      await widget.setSpeed(_speed);
                      await widget.say('This is your selected speech speed.');
                    },
                    icon: const Icon(Icons.speed),
                    label: Text(
                      'Speed: ${_speed < 0.4
                          ? 'Slow'
                          : _speed < 0.55
                          ? 'Normal'
                          : 'Fast'}',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await const MethodChannel(
                          'vibrograph/haptics',
                        ).invokeMethod<void>('test');
                        await widget.say('Vibration test');
                      } on PlatformException {
                        if (mounted)
                          setState(
                            () => _notice = 'Vibration test is unavailable.',
                          );
                      }
                    },
                    icon: const Icon(Icons.vibration),
                    label: const Text('Test buzz'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class PackSetupScreen extends StatefulWidget {
  const PackSetupScreen({
    required this.items,
    required this.initial,
    required this.listen,
    super.key,
  });
  final List<CatalogItem> items;
  final CatalogPreferences? initial;
  final Future<String?> Function() listen;

  @override
  State<PackSetupScreen> createState() => _PackSetupScreenState();
}

class _PackSetupScreenState extends State<PackSetupScreen> {
  late final grades =
      widget.items.expand((item) => item.grades).toSet().toList()
        ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  late String _grade = widget.initial?.grade ?? grades.first;
  late Set<String> _subjects = widget.initial?.subjects.toSet() ?? {};
  bool _listening = false;
  String? _notice;

  List<String> get _available =>
      widget.items
          .where((item) => item.grades.contains(_grade))
          .map((item) => item.subject)
          .toSet()
          .toList()
        ..sort();

  void _selectGrade(String grade) {
    _grade = grade;
    _subjects = _subjects.intersection(_available.toSet());
  }

  Future<void> _listen() async {
    setState(() => _listening = true);
    try {
      final answer = await widget.listen();
      if (answer == null || !mounted) return;
      final spoken = answer.toLowerCase();
      final namedGrade = grades
          .where((grade) => RegExp('\\b$grade\\b').hasMatch(spoken))
          .firstOrNull;
      setState(() {
        if (namedGrade != null) _selectGrade(namedGrade);
        final recognized = _available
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
    final count = widget.items
        .where(
          (item) =>
              item.grades.contains(_grade) && _subjects.contains(item.subject),
        )
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('VibroGraph')),
      bottomNavigationBar: BottomAction(
        child: FilledButton.icon(
          onPressed: count == 0
              ? null
              : () => Navigator.pop(context, (
                  grade: _grade,
                  subjects: _subjects.toList()..sort(),
                )),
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
                      for (final grade in grades)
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
                for (final subject in _available) ...[
                  SelectionTile(
                    title: subject,
                    subtitle:
                        '${widget.items.where((item) => item.grades.contains(_grade) && item.subject == subject).length} diagrams',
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
