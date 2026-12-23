import 'dart:convert';

typedef LearningPackSelection = ({String grade, List<String> subjects});
typedef CatalogIndex = ({List<CatalogEntry> entries, bool isCurrent});

class CatalogEntry {
  CatalogEntry.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      title = json['title'] as String,
      subject = json['subject'] as String,
      chapter = json['chapter'] as String?,
      grades = List<String>.unmodifiable(
        (json['grades'] as List).cast<String>(),
      ),
      aliases = List<String>.unmodifiable(
        (json['aliases'] as List).cast<String>(),
      ),
      fileName = json['file'] as String,
      isDemo = json['demo'] == true {
    if (grades.isEmpty ||
        grades.any((grade) => int.tryParse(grade) == null) ||
        !RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$').hasMatch(id) ||
        !RegExp(r'^[a-z0-9][a-z0-9.-]{0,100}\.json$').hasMatch(fileName)) {
      throw const FormatException('Invalid catalog item');
    }
  }

  final String id;
  final String title;
  final String subject;
  final String? chapter;
  final List<String> grades;
  final List<String> aliases;
  final String fileName;
  final bool isDemo;

  bool matchesPack(LearningPackSelection selection) =>
      grades.contains(selection.grade) && selection.subjects.contains(subject);
}

List<String> availableGrades(Iterable<CatalogEntry> entries) =>
    entries.expand((entry) => entry.grades).toSet().toList()
      ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));

List<String> availableSubjects(Iterable<CatalogEntry> entries) =>
    entries.map((entry) => entry.subject).toSet().toList()..sort();

String _normalizeSearch(String input) => input
    .toLowerCase()
    .replaceFirst(RegExp(r'^\s*(show me|open|find|explore|play)\s+'), '')
    .replaceFirst(RegExp(r'^\s*the\s+'), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

List<CatalogEntry> searchCatalog(List<CatalogEntry> entries, String query) {
  final value = _normalizeSearch(query);
  if (value.isEmpty) return [];
  final exact = entries
      .where(
        (entry) => [
          entry.title,
          ...entry.aliases,
        ].any((name) => _normalizeSearch(name) == value),
      )
      .toList();
  if (exact.isNotEmpty) return exact;
  final words = value.split(' ');
  return entries
      .where(
        (entry) => [entry.title, ...entry.aliases].any((name) {
          final tokens = _normalizeSearch(name).split(' ');
          return words.every(tokens.contains);
        }),
      )
      .toList();
}

List<CatalogEntry> parseCatalogEntries(String content) {
  final index = jsonDecode(content) as Map<String, dynamic>;
  if (index['version'] != 1) {
    throw const FormatException('Unknown catalog version');
  }
  final entries = (index['diagrams'] as List)
      .cast<Map<String, dynamic>>()
      .map(CatalogEntry.fromJson)
      .toList();
  if (entries.map((entry) => entry.id).toSet().length != entries.length ||
      entries.map((entry) => entry.fileName).toSet().length != entries.length) {
    throw const FormatException('Duplicate catalog item');
  }
  return entries;
}
