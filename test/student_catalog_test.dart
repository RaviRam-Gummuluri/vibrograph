import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:vibrograph/student/catalog.dart';
import 'package:vibrograph/student/content_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vibrograph/secure_content');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final bytes = (call.arguments as Map)['bytes'] as Uint8List;
          // Test double for the native cryptographic boundary.
          return Uint8List.fromList(bytes.map((byte) => byte ^ 0xff).toList());
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'migration encrypts existing downloads and can safely be repeated',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'vibrograph_migrate',
      );
      addTearDown(() => folder.delete(recursive: true));
      final store = ContentStore(folder);
      final plaintext = File('${folder.path}/published-heart.v1.json');
      final original = Uint8List.fromList(utf8.encode('original package'));
      await plaintext.writeAsBytes(original);
      await store.migrate();
      expect(await plaintext.exists(), isFalse);
      expect(
        await store.file('published-heart.v1.json').readAsBytes(),
        isNot(original),
      );
      expect(await store.read('published-heart.v1.json'), original);
      await plaintext.writeAsString('stale duplicate');
      await store.migrate();
      expect(await plaintext.exists(), isFalse);
      expect(await store.read('published-heart.v1.json'), original);
    },
  );

  test(
    'failed encryption preserves the source and never saves plaintext',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'vibrograph_failure',
      );
      addTearDown(() => folder.delete(recursive: true));
      final store = ContentStore(folder);
      final legacy = File('${folder.path}/catalog.json');
      await legacy.writeAsString('catalog');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            throw PlatformException(code: 'SECURE_CONTENT_FAILED');
          });
      await expectLater(store.migrate(), throwsA(isA<PlatformException>()));
      expect(await legacy.readAsString(), 'catalog');
      expect(await store.file('catalog.json').exists(), isFalse);
      await expectLater(
        store.write('published-heart.v1.json', [1, 2, 3]),
        throwsA(isA<PlatformException>()),
      );
      expect(await store.file('published-heart.v1.json').exists(), isFalse);
    },
  );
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
      expect(await File('${folder.path}/demo-${heart.file}').exists(), isFalse);
      expect(
        await File('${folder.path}/demo-${heart.file}.vgc').exists(),
        isTrue,
      );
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
