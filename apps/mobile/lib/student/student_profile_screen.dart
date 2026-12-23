import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../storage/student_preferences_store.dart';
import '../ui/student_widgets.dart';
import '../platform/student_haptics.dart';

class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({
    required this.initial,
    required this.speak,
    required this.setRate,
    required this.recognize,
    super.key,
  });
  final StudentProfile? initial;
  final Future<void> Function(String) speak;
  final Future<void> Function(double) setRate;
  final Future<String?> Function() recognize;

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initial?.name,
  );
  late double _speechRate = widget.initial?.speechRate ?? 0.45;
  bool _listening = false;
  String? _statusMessage;

  Future<void> _listen() async {
    if (_listening) return;
    setState(() => _listening = true);
    try {
      final answer = await widget.recognize();
      if (mounted && answer != null) _nameController.text = answer;
    } on PlatformException {
      if (mounted)
        setState(
          () => _statusMessage =
              'Voice input is unavailable. Type your name instead.',
        );
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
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
        onPressed: () => Navigator.pop(context, (
          name: _nameController.text.trim(),
          speechRate: _speechRate,
        )),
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
                controller: _nameController,
                maxLength: 40,
                decoration: const InputDecoration(labelText: 'Name (optional)'),
              ),
              if (_statusMessage != null) Text(_statusMessage!),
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
                        () => _speechRate = _speechRate < 0.4
                            ? 0.45
                            : _speechRate < 0.55
                            ? 0.6
                            : 0.3,
                      );
                      await widget.setRate(_speechRate);
                      await widget.speak('This is your selected speech speed.');
                    },
                    icon: const Icon(Icons.speed),
                    label: Text(
                      'Speed: ${_speechRate < 0.4
                          ? 'Slow'
                          : _speechRate < 0.55
                          ? 'Normal'
                          : 'Fast'}',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await StudentHaptics.testMotor();
                        await widget.speak('Vibration test');
                      } on PlatformException {
                        if (mounted)
                          setState(
                            () => _statusMessage =
                                'Vibration test is unavailable.',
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
