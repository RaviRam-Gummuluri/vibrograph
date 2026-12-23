import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import '../exploration/diagram.dart';
import '../exploration/published_diagram_decoder.dart';
import '../storage/encrypted_content_store.dart';
import 'catalog_models.dart';

class CatalogRepository {
  CatalogRepository(Directory directory, {required Uri? remote})
    : _remote = remote,
      _content = EncryptedContentStore(directory);

  final Uri? _remote;
  final EncryptedContentStore _content;
  final _inFlight = <String, Future<Diagram>>{};

  static const _assets = 'assets/student/';
  static const _indexFile = 'catalog.json';
  static const _maxItemBytes = 8 * 1024 * 1024;

  static Future<CatalogRepository> open(Directory directory) async {
    const config = String.fromEnvironment('VIBROGRAPH_CATALOG_URL');
    final url = config.isEmpty ? null : Uri.parse(config);
    if (url != null &&
        (url.scheme != 'https' ||
            url.host.isEmpty ||
            url.hasQuery ||
            url.hasFragment ||
            !url.path.endsWith('/'))) {
      throw const FormatException(
        'Catalog URL must be an HTTPS base URL ending in /',
      );
    }
    final repository = CatalogRepository(directory, remote: url);
    await repository._content.migrate();
    return repository;
  }

  Future<CatalogIndex> loadIndex() async {
    final server = _remote;
    if (server == null) {
      final content = await rootBundle.loadString('$_assets$_indexFile');
      return (entries: parseCatalogEntries(content), isCurrent: true);
    }
    try {
      final bytes = await _download(server.resolve(_indexFile), 512 * 1024);
      final entries = parseCatalogEntries(utf8.decode(bytes));
      await _content.write(_indexFile, bytes);
      return (entries: entries, isCurrent: true);
    } catch (_) {
      if (await _content.exists(_indexFile)) {
        try {
          final bytes = await _content.read(_indexFile);
          return (
            entries: parseCatalogEntries(utf8.decode(bytes)),
            isCurrent: false,
          );
        } catch (_) {
          // A damaged index can be replaced on the next successful refresh.
        }
      }
      return (entries: const <CatalogEntry>[], isCurrent: false);
    }
  }

  String _cacheName(CatalogEntry entry) =>
      '${_remote == null ? "demo" : "published"}-${entry.fileName}';

  Future<bool> isDownloaded(CatalogEntry entry) =>
      _content.exists(_cacheName(entry));

  Future<Diagram> loadDiagram(CatalogEntry entry) {
    return _inFlight.putIfAbsent(entry.fileName, () async {
      try {
        final name = _cacheName(entry);
        if (await _content.exists(name)) {
          try {
            return await compute(
              decodePublishedDiagram,
              await _content.read(name),
            );
          } catch (_) {
            // Retry a damaged package from its original source.
          }
        }
        final server = _remote;
        final bytes = server == null
            ? Uint8List.sublistView(
                await rootBundle.load('$_assets${entry.fileName}'),
              )
            : await _download(server.resolve(entry.fileName), _maxItemBytes);
        final diagram = await compute(decodePublishedDiagram, bytes);
        await _content.write(name, bytes);
        return diagram;
      } finally {
        _inFlight.remove(entry.fileName);
      }
    });
  }

  Future<Uint8List> _download(Uri url, int limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(url)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != 200 || response.contentLength > limit) {
        throw const HttpException('Catalog download unavailable');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > limit) {
          throw const FormatException('Catalog download too large');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
