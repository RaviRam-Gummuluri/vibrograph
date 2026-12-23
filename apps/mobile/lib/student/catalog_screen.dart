import 'dart:async';

import 'package:flutter/material.dart';

import '../catalog/catalog_models.dart';
import '../ui/student_theme.dart';
import '../ui/student_widgets.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    required this.entries,
    required this.initial,
    required this.isDownloaded,
    required this.onOpen,
    required this.onVoiceSearch,
    super.key,
  });
  final List<CatalogEntry> entries;
  final LearningPackSelection? initial;
  final Future<bool> Function(CatalogEntry) isDownloaded;
  final Future<void> Function(CatalogEntry) onOpen;
  final VoidCallback onVoiceSearch;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  late final _grades = availableGrades(widget.entries);
  late String? _grade = widget.initial?.grade;
  late String? _subject = widget.initial?.subjects.firstOrNull;
  bool _opening = false;

  List<CatalogEntry> get _entriesForGrade => widget.entries
      .where((item) => _grade == null || item.grades.contains(_grade))
      .toList();

  @override
  Widget build(BuildContext context) {
    final gradeEntries = _entriesForGrade;
    final filtered = gradeEntries.where(
      (item) => _subject == null || item.subject == _subject,
    );
    final subjects = availableSubjects(gradeEntries);
    final chapters = <String, List<CatalogEntry>>{};
    for (final item in filtered) {
      (chapters[item.chapter ?? item.subject] ??= []).add(item);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Catalogue'),
        actions: [
          IconButton.filled(
            tooltip: 'Speak to find a diagram',
            style: IconButton.styleFrom(
              backgroundColor: cobalt,
              foregroundColor: Colors.white,
            ),
            onPressed: _opening ? null : widget.onVoiceSearch,
            icon: const Icon(Icons.mic_none),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Class', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final grade in [null, ..._grades])
                      ChoiceChip(
                        label: Semantics(
                          label: grade == null ? 'All classes' : 'Class $grade',
                          excludeSemantics: true,
                          child: Text(grade ?? 'All'),
                        ),
                        selected: _grade == grade,
                        onSelected: (_) => setState(() {
                          _grade = grade;
                          _subject = null;
                        }),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        side: const BorderSide(color: outline, width: 2),
                        selectedColor: const Color(0xffe3eaff),
                        checkmarkColor: cobalt,
                      ),
                  ],
                ),
                const SizedBox(height: 28),
                Text('Subject', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                for (final subject in [null, ...subjects]) ...[
                  SelectionTile(
                    title: subject ?? 'All subjects',
                    subtitle:
                        '${gradeEntries.where((item) => subject == null || item.subject == subject).length} diagrams',
                    selected: _subject == subject,
                    onTap: () => setState(() => _subject = subject),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 20),
                Text('Chapters', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_opening) const LinearProgressIndicator(),
                for (final entry in chapters.entries) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: outline, width: 2),
                    ),
                    child: ExpansionTile(
                      initiallyExpanded: chapters.length == 1,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: Text(
                        entry.key,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      subtitle: Text('${entry.value.length} diagrams'),
                      children: [
                        for (final item in entry.value)
                          ListTile(
                            minTileHeight: 76,
                            enabled: !_opening,
                            title: Text(
                              item.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            trailing: FutureBuilder<bool>(
                              future: widget.isDownloaded(item),
                              builder: (_, snapshot) => snapshot.data == true
                                  ? const StatusPill(
                                      'Offline',
                                      icon: Icons.check_circle_outline,
                                      success: true,
                                    )
                                  : const Icon(
                                      Icons.download_outlined,
                                      color: cobalt,
                                    ),
                            ),
                            onTap: () async {
                              setState(() => _opening = true);
                              try {
                                await widget.onOpen(item);
                              } finally {
                                if (mounted) setState(() => _opening = false);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (chapters.isEmpty)
                  const Text('No diagrams match these filters.'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
