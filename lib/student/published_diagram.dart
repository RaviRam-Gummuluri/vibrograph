import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import '../diagram.dart';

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
