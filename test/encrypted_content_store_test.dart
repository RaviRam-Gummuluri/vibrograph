import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:vibrograph/storage/encrypted_content_store.dart';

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
      final store = EncryptedContentStore(folder);
      final plaintext = File('${folder.path}/published-heart.v1.json');
      final original = Uint8List.fromList(utf8.encode('original package'));
      await plaintext.writeAsBytes(original);
      await store.migrate();
      expect(await plaintext.exists(), isFalse);
      expect(
        await File('${folder.path}/published-heart.v1.json.vgc').readAsBytes(),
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
      final store = EncryptedContentStore(folder);
      final legacy = File('${folder.path}/catalog.json');
      await legacy.writeAsString('catalog');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            throw PlatformException(code: 'SECURE_CONTENT_FAILED');
          });
      await expectLater(store.migrate(), throwsA(isA<PlatformException>()));
      expect(await legacy.readAsString(), 'catalog');
      expect(await store.exists('catalog.json'), isFalse);
      await expectLater(
        store.write('published-heart.v1.json', [1, 2, 3]),
        throwsA(isA<PlatformException>()),
      );
      expect(await store.exists('published-heart.v1.json'), isFalse);
    },
  );
}
