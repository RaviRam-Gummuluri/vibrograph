import 'dart:convert';
import 'dart:io';

import '../catalog/catalog_models.dart';
import 'atomic_file.dart';

typedef StudentProfile = ({String name, double speechRate});

class StudentPreferencesStore {
  StudentPreferencesStore(this._directory);
  final Directory _directory;

  File _file(String name) => File('${_directory.path}/$name.json');

  Future<LearningPackSelection?> readSelection() async {
    try {
      final json = jsonDecode(await _file('preferences').readAsString()) as Map;
      return (
        grade: json['grade'] as String,
        subjects: json['subjects'] is List
            ? (json['subjects'] as List).cast<String>()
            : [json['subject'] as String],
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSelection(LearningPackSelection selection) => atomicWrite(
    _file('preferences'),
    utf8.encode(
      jsonEncode({'grade': selection.grade, 'subjects': selection.subjects}),
    ),
  );

  Future<StudentProfile?> readProfile() async {
    try {
      final json = jsonDecode(await _file('profile').readAsString()) as Map;
      return (
        name: json['name'] as String,
        speechRate: (json['speed'] as num).toDouble().clamp(0.3, 0.6),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveProfile(StudentProfile profile) => atomicWrite(
    _file('profile'),
    utf8.encode(
      jsonEncode({'name': profile.name, 'speed': profile.speechRate}),
    ),
  );
}
