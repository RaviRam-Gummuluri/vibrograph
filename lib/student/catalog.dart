import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import '../diagram.dart';
import 'catalog_models.dart';
import 'published_diagram.dart';
export 'catalog_models.dart';
export 'published_diagram.dart';

class StudentCatalog {
  StudentCatalog(this.directory, {required this.remote});
  final Directory directory;
  final Uri? remote;
  final _inFlight = <String, Future<Diagram>>{};

  static const _assets = 'assets/student/';
  static const _maxItemBytes = 8 * 1024 * 1024;

  static Future<StudentCatalog> open() async {
    const channel = MethodChannel('vibrograph/library');
    final path = await channel.invokeMethod<String>('directory');
    if (path == null) throw const FileSystemException('Storage unavailable');
    final directory = await Directory('$path/student').create(recursive: true);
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
    final catalog = StudentCatalog(directory, remote: url);
    return catalog;
  }

  Future<CatalogIndex> loadIndex() async {
    final server = remote;
    if (server == null) {
      final index = await rootBundle.loadString('${_assets}catalog.json');
      return (items: parseCatalogIndex(index), current: true, online: false);
    }
    final cache = File('${directory.path}/catalog.json');
    try {
      final bytes = await _download(server.resolve('catalog.json'), 512 * 1024);
      final items = parseCatalogIndex(utf8.decode(bytes));
      await atomicWrite(cache, bytes);
      return (items: items, current: true, online: true);
    } catch (_) {
      if (await cache.exists()) {
        try {
          return (
            items: parseCatalogIndex(utf8.decode(await cache.readAsBytes())),
            current: false,
            online: true,
          );
        } catch (_) {
          // A damaged index can be replaced on the next successful refresh.
        }
      }
      return (items: const <CatalogItem>[], current: false, online: true);
    }
  }

  Future<CatalogPreferences?> readPreferences() async {
    final file = File('${directory.path}/preferences.json');
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString()) as Map;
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

  Future<void> savePreferences(CatalogPreferences settings) => atomicWrite(
    File('${directory.path}/preferences.json'),
    utf8.encode(
      jsonEncode({'grade': settings.grade, 'subjects': settings.subjects}),
    ),
  );

  Future<StudentProfile?> readProfile() async {
    final file = File('${directory.path}/profile.json');
    try {
      final data = jsonDecode(await file.readAsString()) as Map;
      return (
        name: data['name'] as String,
        speed: (data['speed'] as num).toDouble().clamp(0.3, 0.6),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveProfile(StudentProfile profile) => atomicWrite(
    File('${directory.path}/profile.json'),
    utf8.encode(jsonEncode({'name': profile.name, 'speed': profile.speed})),
  );

  File _file(CatalogItem item) => File('${directory.path}/${remote == null ? "demo" : "published"}-${item.file}');

  Future<bool> downloaded(CatalogItem item) =>
      _file(item).exists();

  Future<Diagram> get(CatalogItem item) {
    return _inFlight.putIfAbsent(item.file, () async {
      try {
        final file = _file(item);
        if (await file.exists()) {
          try {
            return await compute(
              decodePublishedDiagram,
              await file.readAsBytes(),
            );
          } catch (_) {
            // Retry a damaged package from its original source.
          }
        }
        final server = remote;
        final bytes = server == null
            ? Uint8List.sublistView(
                await rootBundle.load('$_assets${item.file}'),
              )
            : await _download(server.resolve(item.file), _maxItemBytes);
        final diagram = await compute(decodePublishedDiagram, bytes);
        await atomicWrite(file, bytes);
        return diagram;
      } finally {
        _inFlight.remove(item.file);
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

Future<void> atomicWrite(File file, List<int> bytes) async {
  final staging = await file.parent.createTemp('.write-');
  try {
    final temporary = File('${staging.path}/content');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  } finally {
    await staging.delete(recursive: true);
  }
}
