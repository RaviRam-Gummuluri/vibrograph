import 'dart:math' as math;
import 'dart:typed_data';

import 'diagram.dart';

typedef PrintedLabel = ({
  String text,
  int left,
  int top,
  int right,
  int bottom,
});
typedef LabelledInput = ({
  int width,
  int height,
  Uint8List gray,
  List<PrintedLabel> words,
  List<PrintedLabel> captions,
});

/// Maps names on the full image before cropping so external labels can link
/// to regions even if the printed words are outside the tactile canvas.
Diagram processLabelledDiagram(LabelledInput input) {
  final (:width, :height, :gray, :words, :captions) = input;
  for (final word in words) {
    for (var y = word.top; y < word.bottom; y++) {
      gray.fillRange(y * width + word.left, y * width + word.right, 255);
    }
  }
  final map = processDiagram((width: width, height: height, gray: gray));
  if (map.count == 0) return map;

  final candidates = <int, Set<String>>{};
  final printedLabels = <String>{};
  for (final label in captions) {
    final text = label.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length < 2 ||
        text.length > 45 ||
        text.split(' ').length > 6 ||
        RegExp(
          r'^(fig(ure)?\b|\d+[.)]\s)',
          caseSensitive: false,
        ).hasMatch(text) ||
        !RegExp(r'[a-zA-Z]').hasMatch(text)) {
      continue;
    }
    final region = _match(map, label);
    printedLabels.add(text);
    if (region > 0) {
      (candidates[region] ??= {}).add(text);
    }
  }
  final names = <int, String>{
    for (final entry in candidates.entries)
      if (entry.value.length == 1) entry.key: entry.value.single,
  };
  return _crop(map, names, printedLabels.toList(growable: false));
}

int _match(Diagram map, PrintedLabel label) {
  final x = (label.left + label.right) ~/ 2;
  final y = (label.top + label.bottom) ~/ 2;
  final inside = map.hit(x, y);
  final targets = <int>{};
  final maxLength = math.min(160, math.max(map.width, map.height) ~/ 5);
  final maxGap = math.max(5, math.max(map.width, map.height) ~/ 90);
  for (var direction = 0; direction < 32; direction++) {
    final angle = direction * math.pi / 16;
    final dx = math.cos(angle);
    final dy = math.sin(angle);
    final halfWidth = dx > 0 ? label.right - x : x - label.left;
    final halfHeight = dy > 0 ? label.bottom - y : y - label.top;
    final start = math
        .min(
          dx == 0 ? double.infinity : halfWidth / dx.abs(),
          dy == 0 ? double.infinity : halfHeight / dy.abs(),
        )
        .floor();
    var run = 0;
    for (var distance = start; distance < start + maxLength; distance++) {
      final hit = map.hit(
        (x + distance * dx).round(),
        (y + distance * dy).round(),
      );
      if (hit < 0) {
        run++;
        continue;
      }
      if (run > 0) {
        if (run >= 10 && hit > 0 && hit != inside) targets.add(hit);
        break;
      }
      if (distance - start > maxGap || (hit > 0 && hit != inside)) break;
    }
  }
  if (targets.length == 1) return targets.single;
  if (targets.isNotEmpty || inside <= 0) return 0;

  // An inline label must fit inside a single region. A label crossing an
  // outline or spanning adjacent parts is too ambiguous to announce.
  for (final point in [
    (label.left, label.top),
    (label.right - 1, label.top),
    (label.left, label.bottom - 1),
    (label.right - 1, label.bottom - 1),
  ]) {
    if (map.hit(point.$1, point.$2) != inside) return 0;
  }
  return inside;
}

Diagram _crop(Diagram map, Map<int, String> names, List<String> printedLabels) {
  var left = map.width;
  var top = map.height;
  var right = 0;
  var bottom = 0;
  for (var p = 0; p < map.regions.length; p++) {
    if (map.regions[p] == 0) continue;
    final x = p % map.width;
    final y = p ~/ map.width;
    left = math.min(left, x);
    top = math.min(top, y);
    right = math.max(right, x + 1);
    bottom = math.max(bottom, y + 1);
  }
  final margin = math.max(12, math.max(right - left, bottom - top) ~/ 14);
  left = math.max(0, left - margin);
  top = math.max(0, top - margin);
  right = math.min(map.width, right + margin);
  bottom = math.min(map.height, bottom + margin);

  final width = right - left;
  final height = bottom - top;
  final lines = Uint8List(width * height);
  final regions = Uint16List(width * height);
  for (var y = 0; y < height; y++) {
    final source = (top + y) * map.width + left;
    lines.setRange(y * width, (y + 1) * width, map.lines, source);
    regions.setRange(y * width, (y + 1) * width, map.regions, source);
  }
  final centers = [
    for (final point in map.centers) math.Point(point.x - left, point.y - top),
  ];
  return Diagram(
    width,
    height,
    lines,
    regions,
    centers,
    map.tooDetailed,
    labels: Map.unmodifiable(names),
    cropLeft: left,
    cropTop: top,
    printedLabels: printedLabels,
  );
}
