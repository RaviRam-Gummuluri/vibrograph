import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/catalog/catalog_models.dart';
import 'package:vibrograph/catalog/catalog_repository.dart';

// Flutter installs an HTTP test override by default. This test intentionally
// connects to a loopback server serving the exact API/browser artifact bytes.
class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const fixturePath = String.fromEnvironment('VIBROGRAPH_CONTRACT_DIR');
  const secureChannel = MethodChannel('vibrograph/secure_content');

  test(
    'published packages can be downloaded, updated and reopened offline',
    () async {
      expect(
        fixturePath,
        isNotEmpty,
        reason:
            'Run the admin integration suite and provide its contract directory.',
      );
      final fixtures = Directory(fixturePath);
      final files = {
        for (final file in fixtures.listSync().whereType<File>())
          file.uri.pathSegments.last: file,
      };
      expect(files.keys, containsAll(['catalog-before.json', 'catalog.json']));

      final cache = await Directory.systemTemp.createTemp(
        'vibrograph_contract',
      );
      addTearDown(() => cache.delete(recursive: true));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(secureChannel, (call) async {
        // Host-side integration double for Android Keystore. The real AES-GCM
        // implementation is covered by the native Android unit tests.
        final bytes = (call.arguments as Map)['bytes'] as Uint8List;
        return Uint8List.fromList(bytes.map((byte) => byte ^ 0xff).toList());
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(secureChannel, null),
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var closed = false;
      addTearDown(() async {
        if (!closed) await server.close(force: true);
      });
      var indexName = 'catalog-before.json';
      final downloads = <String, int>{};
      server.listen((request) async {
        final segments = request.uri.pathSegments;
        if (segments.length != 2 || segments.first != 'diagrams') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final name = segments.last == 'catalog.json'
            ? indexName
            : segments.last;
        final file = files[name];
        if (file == null) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          downloads.update(name, (count) => count + 1, ifAbsent: () => 1);
          final bytes = await file.readAsBytes();
          request.response.headers.contentType = ContentType.json;
          request.response.contentLength = bytes.length;
          request.response.add(bytes);
        }
        await request.response.close();
      });

      await HttpOverrides.runWithHttpOverrides(() async {
        final remote = Uri.parse('http://127.0.0.1:${server.port}/diagrams/');
        final repository = CatalogRepository(cache, remote: remote);
        final firstIndex = await repository.loadIndex();
        expect(firstIndex.isCurrent, isTrue);
        final firstEntry = searchCatalog(
          firstIndex.entries,
          'Show me the integration diagram',
        ).single;
        expect(firstEntry.id, 'integration-diagram');
        expect(
          firstEntry.matchesPack((grade: '8', subjects: ['Biology'])),
          isTrue,
        );
        expect(await repository.isDownloaded(firstEntry), isFalse);
        final first = await repository.loadDiagram(firstEntry);
        expect(first.count, 2);
        expect(
          first.labels.values,
          containsAll(['Left rectangle', 'Right triangle']),
        );
        expect(
          first.descriptions.values,
          contains('The rectangle is on the left.'),
        );
        expect(first.originalImage, isNotEmpty);
        expect(first.lines, contains(1));
        for (final (index, point) in first.centers.indexed) {
          expect(first.hit(point.x, point.y), index + 1);
        }
        final firstCache = File(
          '${cache.path}/published-${firstEntry.fileName}.vgc',
        );
        expect(await firstCache.exists(), isTrue);
        expect(
          await firstCache.readAsBytes(),
          isNot(equals(await files[firstEntry.fileName]!.readAsBytes())),
        );
        expect(
          await File('${cache.path}/published-${firstEntry.fileName}').exists(),
          isFalse,
        );
        expect(downloads[firstEntry.fileName], 1);

        // A damaged cached package is repaired from its immutable source.
        await firstCache.writeAsBytes([0, 1, 2, 3]);
        expect((await repository.loadDiagram(firstEntry)).count, 2);
        expect(downloads[firstEntry.fileName], 2);

        indexName = 'catalog.json';
        final nextIndex = await repository.loadIndex();
        final nextEntry = searchCatalog(
          nextIndex.entries,
          'integration shapes',
        ).single;
        expect(nextEntry.fileName, isNot(firstEntry.fileName));
        expect(await repository.isDownloaded(nextEntry), isFalse);
        final next = await repository.loadDiagram(nextEntry);
        expect(
          next.descriptions.values,
          contains('The left rectangle was updated.'),
        );
        expect(await repository.isDownloaded(firstEntry), isTrue);
        expect(await repository.isDownloaded(nextEntry), isTrue);

        await server.close(force: true);
        closed = true;
        final reopened = CatalogRepository(cache, remote: remote);
        final offlineIndex = await reopened.loadIndex();
        expect(offlineIndex.isCurrent, isFalse);
        expect(offlineIndex.entries.single.fileName, nextEntry.fileName);
        expect(
          (await reopened.loadDiagram(nextEntry)).descriptions.values,
          contains('The left rectangle was updated.'),
        );
        expect(
          (await reopened.loadDiagram(firstEntry)).descriptions.values,
          contains('The rectangle is on the left.'),
        );
      }, _LoopbackHttpOverrides());
    },
  );
}
