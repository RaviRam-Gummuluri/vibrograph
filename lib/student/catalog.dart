import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import '../diagram.dart';
import 'catalog_models.dart';
export 'catalog_models.dart';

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

Diagram decodePublishedDiagram(Uint8List bytes) {
  final entry = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final width = entry['width'] as int;
  final height = entry['height'] as int;
  final parts = (entry['parts'] as List).cast<Map<String, dynamic>>();
  if (entry['version'] != 1 ||
      width < 1 ||
      height < 1 ||
      width > 1536 ||
      height > 1536 ||
      parts.isEmpty ||
      parts.length > 99) {
    throw const FormatException('Invalid diagram package');
  }
  final runs = <List<int>>[];
  for (final part in parts) {
    final values = (part['selection'] as List).cast<int>();
    if (values.isEmpty || values.length.isOdd) {
      throw const FormatException('Invalid selection');
    }
    var end = 0;
    for (var i = 0; i < values.length; i += 2) {
      final start = values[i];
      final length = values[i + 1];
      if (start < end || length <= 0 || start + length > width * height) {
        throw const FormatException('Invalid selection run');
      }
      end = start + length;
    }
    runs.add(values);
  }
  final order = List<int>.generate(parts.length, (index) => index);
  int area(int index) {
    final values = runs[index];
    var result = 0;
    for (var i = 1; i < values.length; i += 2) {
      result += values[i];
    }
    return result;
  }

  final sizes = order.map(area).toList();
  order.sort((a, b) {
    final bySize = sizes[b].compareTo(sizes[a]);
    return bySize == 0 ? a.compareTo(b) : bySize;
  });
  final regions = Uint16List(width * height);
  for (final index in order) {
    final values = runs[index];
    for (var i = 0; i < values.length; i += 2) {
      regions.fillRange(values[i], values[i] + values[i + 1], index + 1);
    }
  }
  final lines = Uint8List(regions.length);
  final remap = <int, int>{};
  final centers = <math.Point<int>>[];
  final labels = <int, String>{};
  final descriptions = <int, String>{};
  final counts = List<int>.filled(parts.length + 1, 0);
  final sumX = List<int>.filled(parts.length + 1, 0);
  final sumY = List<int>.filled(parts.length + 1, 0);
  final interior = List<int>.filled(parts.length + 1, -1);
  for (var p = 0; p < regions.length; p++) {
    final id = regions[p];
    if (id == 0) continue;
    counts[id]++;
    final x = p % width;
    final y = p ~/ width;
    sumX[id] += x;
    sumY[id] += y;
    if (x == 0 ||
        x == width - 1 ||
        y == 0 ||
        y == height - 1 ||
        regions[p - 1] != id ||
        regions[p + 1] != id ||
        regions[p - width] != id ||
        regions[p + width] != id) {
      lines[p] = 1;
    }
  }
  final distances = List<double>.filled(parts.length + 1, double.infinity);
  for (var p = 0; p < regions.length; p++) {
    final id = regions[p];
    if (id == 0 || lines[p] != 0) continue;
    final dx = p % width - sumX[id] / counts[id];
    final dy = p ~/ width - sumY[id] / counts[id];
    final distance = dx * dx + dy * dy;
    if (distance < distances[id]) {
      distances[id] = distance;
      interior[id] = p;
    }
  }
  for (var id = 1; id <= parts.length; id++) {
    if (interior[id] < 0 && counts[id] > 0) {
      // A selection thinner than three pixels still needs a touchable interior.
      final p = regions.indexOf(id);
      lines[p] = 0;
      interior[id] = p;
    }
    if (interior[id] < 0) continue;
    final p = interior[id];
    final next = centers.length + 1;
    remap[id] = next;
    centers.add(math.Point(p % width, p ~/ width));
    final part = parts[id - 1];
    labels[next] = part['label'] as String;
    descriptions[next] = [
      part['description'],
      part['note'],
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' ');
  }
  for (var p = 0; p < regions.length; p++) {
    regions[p] = remap[regions[p]] ?? 0;
  }
  return Diagram(
    width,
    height,
    lines,
    regions,
    centers,
    false,
    labels: labels,
    descriptions: descriptions,
    originalImage: switch (entry['image']) {
      final String data
          when data.startsWith('data:image/jpeg;base64,') ||
              data.startsWith('data:image/png;base64,') =>
        base64Decode(data.substring(data.indexOf(',') + 1)),
      _ => null,
    },
  );
}
