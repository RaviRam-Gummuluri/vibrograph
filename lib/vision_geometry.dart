import 'dart:convert';
import 'dart:math' as math;

import 'diagram.dart';

typedef VisionPart = ({String name, int x, int y, List<int> box});

Map<String, dynamic> visionJson(String? response) {
  final start = response?.indexOf('{') ?? -1;
  final end = response?.lastIndexOf('}') ?? -1;
  if (response == null || start < 0 || end < start) {
    throw const FormatException('Missing model JSON');
  }
  final value = jsonDecode(response.substring(start, end + 1));
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Expected a model JSON object');
  }
  return value;
}

List<VisionPart> decodeVisionParts(String? response) {
  final entries = visionJson(response)['parts'];
  if (entries is! List) throw const FormatException('Missing model parts');
  final result = <VisionPart>[];
  for (final entry in entries.take(12)) {
    if (entry is! Map<String, dynamic>) continue;
    final rawName = entry['name'];
    final box = entry['box'];
    final point = entry['point'];
    if (rawName is! String ||
        box is! List ||
        point is! List ||
        box.length != 4 ||
        point.length != 2)
      continue;
    final name = rawName.trim();
    if (name.isEmpty ||
        name.length > 45 ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9 -]*$').hasMatch(name) ||
        RegExp(
          r'^(unknown|unsure|none|region|part|marker)\b',
          caseSensitive: false,
        ).hasMatch(name)) {
      continue;
    }
    if ([...box, ...point].any((v) => v is! int || v < 0 || v > 1000)) continue;
    final bounds = box.cast<int>();
    final x = point[0] as int;
    final y = point[1] as int;
    if (bounds[0] >= bounds[2] ||
        bounds[1] >= bounds[3] ||
        x < bounds[0] ||
        x > bounds[2] ||
        y < bounds[1] ||
        y > bounds[3])
      continue;
    result.add((name: name, x: x, y: y, box: bounds));
  }
  return result;
}

Map<int, VisionPart> matchVisionParts(
  Diagram map,
  List<VisionPart> parts,
  int sourceWidth,
  int sourceHeight,
) {
  int localX(int x) => (x * (sourceWidth - 1) / 1000).round() - map.cropLeft;
  int localY(int y) => (y * (sourceHeight - 1) / 1000).round() - map.cropTop;
  final matches = <int, VisionPart>{};
  final conflicts = <int>{};
  for (final part in parts) {
    final id = map.hit(localX(part.x), localY(part.y));
    if (id <= 0 || map.labels.containsKey(id) || conflicts.contains(id))
      continue;
    final left = math.max(0, localX(part.box[0]));
    final top = math.max(0, localY(part.box[1]));
    final right = math.min(map.width - 1, localX(part.box[2]));
    final bottom = math.min(map.height - 1, localY(part.box[3]));
    var same = 0;
    var total = 0;
    final step = math.max(1, math.max(right - left, bottom - top) ~/ 24);
    for (var y = top; y <= bottom; y += step) {
      for (var x = left; x <= right; x += step) {
        if (map.hit(x, y) == id) same++;
        total++;
      }
    }
    if (total == 0 || same * 5 < total) continue;
    final previous = matches[id];
    if (previous != null &&
        previous.name.toLowerCase() != part.name.toLowerCase()) {
      matches.remove(id);
      conflicts.add(id);
    } else {
      matches[id] = part;
    }
  }
  return matches;
}
