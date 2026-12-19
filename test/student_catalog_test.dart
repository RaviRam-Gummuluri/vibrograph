import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'package:vibrograph/student/catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'caches the requested diagram separately from its catalog entry',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'vibrograph_student',
      );
      addTearDown(() => folder.delete(recursive: true));
      final store = StudentCatalog(folder, remote: null);
      final index = await store.loadIndex();
      final heart = searchCatalog(index.items, 'heart').single;
      expect(await store.downloaded(heart), isFalse);
      final first = store.get(heart);
      expect(identical(first, store.get(heart)), isTrue);
      expect((await first).count, greaterThan(1));
      expect(await store.downloaded(heart), isTrue);
      expect(await File('${folder.path}/demo-${heart.file}').exists(), isTrue);
      expect(
        (await store.get(heart)).labels.values,
        contains('Left Ventricle'),
      );
    },
  );

  test(
    'voice requests search the whole catalog without conflating systems',
    () {
      final catalog =
          jsonDecode(File('assets/student/catalog.json').readAsStringSync())
              as Map;
      final items = (catalog['diagrams'] as List)
          .cast<Map<String, dynamic>>()
          .map(CatalogItem.new)
          .toList();
      expect(searchCatalog(items, 'Show me the heart.').single.id, 'heart');
      expect(searchCatalog(items, 'Water cycle').single.id, 'water-cycle');
      expect(searchCatalog(items, 'cardiovascular system'), isEmpty);
    },
  );

  test(
    'published raster selections create curved interiors and boundaries',
    () {
      final bytes = File('assets/student/heart.v1.json').readAsBytesSync();
      final diagram = decodePublishedDiagram(bytes);
      expect(diagram.originalImage, isNotEmpty);
      expect(
        diagram.labels.values,
        containsAll(['Aorta', 'Left Ventricle', 'Right Ventricle']),
      );
      expect(diagram.lines, contains(1));
      for (final (index, point) in diagram.centers.indexed) {
        expect(diagram.hit(point.x, point.y), index + 1);
      }
      expect(
        diagram.descriptions.values.any((value) => value.contains('blood')),
        isTrue,
      );
    },
  );

  test('invalid raster runs are rejected before decoding', () {
    final bytes = Uint8List.fromList(
      utf8.encode(
        '{"version":1,"width":3,"height":3,"parts":[{"label":"A","selection":[7,10]}]}',
      ),
    );
    expect(() => decodePublishedDiagram(bytes), throwsFormatException);
  });
}
