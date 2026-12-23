import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/storage/student_preferences_store.dart';

void main() {
  test(
    'reads existing student preferences and keeps the same storage format',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'vibrograph_preferences',
      );
      addTearDown(() => folder.delete(recursive: true));
      final store = StudentPreferencesStore(folder);
      await File(
        '${folder.path}/preferences.json',
      ).writeAsString('{"grade":"10","subject":"Biology"}');
      await File(
        '${folder.path}/profile.json',
      ).writeAsString('{"name":"Student","speed":0.45}');
      final legacySelection = await store.readSelection();
      expect(legacySelection?.grade, '10');
      expect(legacySelection?.subjects, ['Biology']);
      expect(await store.readProfile(), (name: 'Student', speechRate: 0.45));
      await store.saveSelection((
        grade: '7',
        subjects: ['Biology', 'Earth Science'],
      ));
      await store.saveProfile((name: 'Student', speechRate: 0.6));
      final selection = await store.readSelection();
      expect(selection?.grade, '7');
      expect(selection?.subjects, ['Biology', 'Earth Science']);
      expect(await store.readProfile(), (name: 'Student', speechRate: 0.6));
      expect(
        await File('${folder.path}/profile.json').readAsString(),
        contains('"speed":0.6'),
      );
    },
  );
}
