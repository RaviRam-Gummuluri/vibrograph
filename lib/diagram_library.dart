import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'diagram.dart';

typedef SavedDiagram = ({String title, Diagram diagram});

class DiagramLibrary {
  static const _channel = MethodChannel('vibrograph/library');

  Future<Directory> _directory() async {
    final path = await _channel.invokeMethod<String>('directory');
    if (path == null) throw const FileSystemException('Library unavailable');
    return Directory(path).create(recursive: true);
  }

  Future<void> save(String title, Diagram map) async {
    final dir = await _directory();
    final data = await compute(_encode, (title: title, diagram: map));
    final name = base64Url.encode(utf8.encode(title));
    final file = File(
      '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_$name.vibro',
    );
    await atomicWrite(file, data);
  }

  Future<List<File>> entries() async {
    final dir = await _directory();
    return (await dir
          .list()
          .where((entry) => entry is File && entry.path.endsWith('.vibro'))
          .cast<File>()
          .toList())
      ..sort((a, b) => b.path.compareTo(a.path));
  }

  Future<SavedDiagram> read(File file) async =>
      compute(_decode, await file.readAsBytes());

  String titleOf(File file) {
    final name = file.uri.pathSegments.last;
    try {
      return utf8.decode(
        base64Url.decode(
          name.substring(name.indexOf('_') + 1, name.length - '.vibro'.length),
        ),
      );
    } on FormatException {
      return 'Saved diagram';
    }
  }
}

List<int> _encode(SavedDiagram entry) {
  final map = entry.diagram;
  final regions = Uint8List(map.regions.length);
  for (var i = 0; i < regions.length; i++) {
    regions[i] = map.regions[i];
  }
  return gzip.encode(
    utf8.encode(
      jsonEncode({
        'version': 1,
        'title': entry.title,
        'width': map.width,
        'height': map.height,
        'lines': base64Encode(map.lines),
        'regions': base64Encode(regions),
        'centers': [
          for (final p in map.centers) [p.x, p.y],
        ],
        'labels': map.labels.map((id, name) => MapEntry('$id', name)),
        'suggestions': map.suggestions.map((id, name) => MapEntry('$id', name)),
        'printed': map.printedLabels,
        'tooDetailed': map.tooDetailed,
      }),
    ),
  );
}

SavedDiagram _decode(Uint8List compressed) {
  final map =
      jsonDecode(utf8.decode(gzip.decode(compressed))) as Map<String, dynamic>;
  if (map['version'] != 1)
    throw const FormatException('Unsupported diagram format');
  final width = map['width'] as int;
  final height = map['height'] as int;
  final lines = base64Decode(map['lines'] as String);
  final regions = base64Decode(map['regions'] as String);
  if (width <= 0 ||
      height <= 0 ||
      width * height != lines.length ||
      lines.length != regions.length) {
    throw const FormatException('Invalid diagram dimensions');
  }
  Map<int, String> names(String key) => (map[key] as Map<String, dynamic>).map(
    (id, value) => MapEntry(int.parse(id), value as String),
  );
  return (
    title: map['title'] as String,
    diagram: Diagram(
      width,
      height,
      lines,
      Uint16List.fromList(regions),
      [
        for (final point in map['centers'] as List)
          math.Point(point[0] as int, point[1] as int),
      ],
      map['tooDetailed'] as bool,
      labels: names('labels'),
      suggestions: names('suggestions'),
      printedLabels: (map['printed'] as List).cast<String>(),
    ),
  );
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
