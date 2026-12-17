import 'dart:math' as math;
import 'dart:typed_data';

class Diagram {
  const Diagram(
    this.width,
    this.height,
    this.lines,
    this.regions,
    this.centers,
    this.tooDetailed, {
    this.labels = const {},
    this.suggestions = const {},
    this.cropLeft = 0,
    this.cropTop = 0,
    this.printedLabels = const [],
    this.descriptions = const {},
    this.originalImage,
    this.visionNote,
  });

  final int width;
  final int height;
  final Uint8List lines;
  final Uint16List regions;
  final List<math.Point<int>> centers;
  final bool tooDetailed;
  final Map<int, String> labels;
  final Map<int, String> suggestions;
  final int cropLeft;
  final int cropTop;
  final List<String> printedLabels;
  final Map<int, String> descriptions;
  final Uint8List? originalImage;
  final String? visionNote;
  int get count => centers.length;
  String nameOf(int region) {
    final suggestion = suggestions[region];
    return labels[region] ??
        (suggestion != null
            ? 'Possible $suggestion'
            : 'Unidentified part $region');
  }

  Diagram withSuggestions(Map<int, String> names, {String? note}) => Diagram(
    width,
    height,
    lines,
    regions,
    centers,
    tooDetailed,
    labels: labels,
    suggestions: names,
    cropLeft: cropLeft,
    cropTop: cropTop,
    printedLabels: printedLabels,
    descriptions: descriptions,
    originalImage: originalImage,
    visionNote: note,
  );

  // Negative values represent a boundary, and zero is exterior.
  int hit(int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return 0;
    final index = y * width + x;
    return lines[index] == 0 ? regions[index] : -1;
  }
}

typedef DiagramInput = ({int width, int height, Uint8List gray});

Diagram processDiagram(DiagramInput input) {
  final (:width, :height, :gray) = input;
  // A small blur removes isolated camera noise without erasing thin lines.
  final blurred = Uint8List(gray.length);
  final stride = width + 1;
  final integral = Int32List(stride * (height + 1));
  for (var y = 0; y < height; y++) {
    var rowSum = 0;
    for (var x = 0; x < width; x++) {
      final p = y * width + x;
      var sum = 4 * gray[p];
      sum += gray[x > 0 ? p - 1 : p] + gray[x + 1 < width ? p + 1 : p];
      sum += gray[y > 0 ? p - width : p] + gray[y + 1 < height ? p + width : p];
      blurred[p] = sum ~/ 8;
      rowSum += blurred[p];
      final q = (y + 1) * stride + x + 1;
      integral[q] = integral[q - stride] + rowSum;
    }
  }

  final ink = Uint8List(gray.length);
  final radius = math.max(6, math.max(width, height) ~/ 48);
  // A wide black stroke can contain pixels as dark as their local mean.
  // Keep strong ink when the page border indicates evenly lit light paper.
  final solidInkLimit = _solidInkLimit(gray, width, height);
  for (var y = 0; y < height; y++) {
    final top = math.max(0, y - radius) * stride;
    final bottom = math.min(height, y + radius + 1) * stride;
    for (var x = 0; x < width; x++) {
      final left = math.max(0, x - radius);
      final right = math.min(width, x + radius + 1);
      final sum =
          integral[bottom + right] -
          integral[bottom + left] -
          integral[top + right] +
          integral[top + left];
      final area = ((bottom - top) ~/ stride) * (right - left);
      final p = y * width + x;
      if (gray[p] <= solidInkLimit || (blurred[p] + 13) * area < sum)
        ink[p] = 1;
    }
  }

  final closeRadius = math.max(1, math.max(width, height) ~/ 400);
  final closed = _morph(
    _morph(ink, width, height, closeRadius, true),
    width,
    height,
    closeRadius,
    false,
  );
  final lines = _morph(closed, width, height, closeRadius, true);
  return _numberRegions(lines, width, height);
}

int _solidInkLimit(Uint8List gray, int width, int height) {
  final border = <int>[
    for (var x = 0; x < width; x += 4) ...[
      gray[x],
      gray[(height - 1) * width + x],
    ],
    for (var y = 0; y < height; y += 4) ...[
      gray[y * width],
      gray[y * width + width - 1],
    ],
  ]..sort();
  final low = border[border.length ~/ 10];
  final high = border[border.length * 9 ~/ 10];
  return low >= 205 && high - low <= 25 ? 125 : -1;
}

// A square morphological kernel can be applied in two linear passes.
Uint8List _morph(
  Uint8List source,
  int width,
  int height,
  int radius,
  bool dilate,
) {
  Uint8List pass(Uint8List data, int length, int rows, int step, int advance) {
    final result = Uint8List(data.length);
    for (var row = 0; row < rows; row++) {
      final start = row * advance;
      var sum = 0;
      for (var x = 0; x < math.min(radius, length); x++) {
        sum += data[start + x * step];
      }
      for (var x = 0; x < length; x++) {
        final add = x + radius;
        final drop = x - radius - 1;
        if (add < length) sum += data[start + add * step];
        if (drop >= 0) sum -= data[start + drop * step];
        final count = math.min(length - 1, add) - math.max(0, drop + 1) + 1;
        result[start + x * step] = (dilate ? sum > 0 : sum == count) ? 1 : 0;
      }
    }
    return result;
  }

  return pass(pass(source, width, height, 1, width), height, width, width, 1);
}

Diagram _numberRegions(Uint8List lines, int width, int height) {
  final visited = Uint8List(lines.length);
  final regions = Uint16List(lines.length);
  final queue = Int32List(lines.length);
  final centers = <math.Point<int>>[];
  final minArea = math.max(40, lines.length ~/ 1800);
  var tiny = 0;
  var enclosed = 0;

  for (var start = 0; start < lines.length; start++) {
    if (lines[start] != 0 || visited[start] != 0) continue;
    var tail = 0;
    void add(int p) {
      if (lines[p] == 0 && visited[p] == 0) {
        visited[p] = 1;
        queue[tail++] = p;
      }
    }

    add(start);
    var exterior = false;
    var sumX = 0;
    var sumY = 0;
    for (var head = 0; head < tail; head++) {
      final p = queue[head];
      final x = p % width;
      final y = p ~/ width;
      sumX += x;
      sumY += y;
      if (x == 0 || y == 0 || x == width - 1 || y == height - 1) {
        exterior = true;
      }
      if (x > 0) add(p - 1);
      if (x + 1 < width) add(p + 1);
      if (y > 0) add(p - width);
      if (y + 1 < height) add(p + width);
    }
    if (exterior) continue;
    enclosed++;
    if (tail < minArea) {
      tiny++;
      continue;
    }
    if (centers.length == 99) continue;
    final number = centers.length + 1;
    final cx = sumX / tail;
    final cy = sumY / tail;
    var best = queue[0];
    var bestDistance = double.infinity;
    for (var i = 0; i < tail; i++) {
      final p = queue[i];
      regions[p] = number;
      final dx = p % width - cx;
      final dy = p ~/ width - cy;
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        best = p;
        bestDistance = distance;
      }
    }
    centers.add(math.Point(best % width, best ~/ width));
  }
  return Diagram(
    width,
    height,
    lines,
    regions,
    centers,
    tiny >= 12 || enclosed > 30,
  );
}
