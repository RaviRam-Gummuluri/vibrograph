import 'dart:convert';

class CatalogItem {
  CatalogItem(Map<String, dynamic> json)
    : id = json['id'] as String,
      title = json['title'] as String,
      subject = json['subject'] as String,
      chapter = json['chapter'] as String?,
      grades = (json['grades'] as List).cast<String>(),
      aliases = (json['aliases'] as List).cast<String>(),
      file = json['file'] as String,
      demo = json['demo'] == true {
    if (grades.isEmpty ||
        grades.any((grade) => int.tryParse(grade) == null) ||
        !RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$').hasMatch(id) ||
        !RegExp(r'^[a-z0-9][a-z0-9.-]{0,100}\.json$').hasMatch(file)) {
      throw const FormatException('Invalid catalog item');
    }
  }

  final String id;
  final String title;
  final String subject;
  final String? chapter;
  final List<String> grades;
  final List<String> aliases;
  final String file;
  final bool demo;
}

String _normalize(String input) => input
    .toLowerCase()
    .replaceFirst(RegExp(r'^\s*(show me|open|find|explore|play)\s+'), '')
    .replaceFirst(RegExp(r'^\s*the\s+'), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

List<CatalogItem> searchCatalog(List<CatalogItem> items, String query) {
  final value = _normalize(query);
  if (value.isEmpty) return [];
  final exact = items
      .where(
        (item) => [
          item.title,
          ...item.aliases,
        ].any((name) => _normalize(name) == value),
      )
      .toList();
  if (exact.isNotEmpty) return exact;
  final words = value.split(' ');
  return items
      .where(
        (item) => [item.title, ...item.aliases].any((name) {
          final tokens = _normalize(name).split(' ');
          return words.every(tokens.contains);
        }),
      )
      .toList();
}

typedef CatalogIndex = ({List<CatalogItem> items, bool current, bool online});
typedef CatalogPreferences = ({String grade, List<String> subjects});
typedef StudentProfile = ({String name, double speed});

List<CatalogItem> parseCatalogIndex(String content) {
  final index = jsonDecode(content) as Map<String, dynamic>;
  if (index['version'] != 1)
    throw const FormatException('Unknown catalog version');
  final items = (index['diagrams'] as List)
      .cast<Map<String, dynamic>>()
      .map(CatalogItem.new)
      .toList();
  if (items.map((item) => item.id).toSet().length != items.length ||
      items.map((item) => item.file).toSet().length != items.length) {
    throw const FormatException('Duplicate catalog item');
  }
  return items;
}
