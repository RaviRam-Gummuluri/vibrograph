import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:vibrograph/catalog/catalog_models.dart';
import 'package:vibrograph/catalog/catalog_repository.dart';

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
    'caches the requested diagram separately from its catalog entry',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'vibrograph_student',
      );
      addTearDown(() => folder.delete(recursive: true));
      final store = CatalogRepository(folder, remote: null);
      final index = await store.loadIndex();
      final heart = searchCatalog(index.entries, 'heart').single;
      expect(await store.isDownloaded(heart), isFalse);
      final first = store.loadDiagram(heart);
      expect(identical(first, store.loadDiagram(heart)), isTrue);
      expect((await first).count, greaterThan(1));
      expect(await store.isDownloaded(heart), isTrue);
      expect(
        await File('${folder.path}/demo-${heart.fileName}').exists(),
        isFalse,
      );
      expect(
        await File('${folder.path}/demo-${heart.fileName}.vgc').exists(),
        isTrue,
      );
      expect(
        (await store.loadDiagram(heart)).labels.values,
        contains('Left Ventricle'),
      );
    },
  );

  test(
    'voice requests search the whole catalog without conflating systems',
    () {
      final entries = parseCatalogEntries(
        File('assets/student/catalog.json').readAsStringSync(),
      );
      expect(searchCatalog(entries, 'Show me the heart.').single.id, 'heart');
      expect(searchCatalog(entries, 'Water cycle').single.id, 'water-cycle');
      expect(searchCatalog(entries, 'cardiovascular system'), isEmpty);
    },
  );
}
