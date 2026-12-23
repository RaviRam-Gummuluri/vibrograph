import 'dart:math' as math;
import 'dart:typed_data';

class Diagram {
  const Diagram(
    this.width,
    this.height,
    this.lines,
    this.regions,
    this.centers, {
    this.labels = const {},
    this.descriptions = const {},
    this.originalImage,
  });

  final int width;
  final int height;
  final Uint8List lines;
  final Uint16List regions;
  final List<math.Point<int>> centers;
  final Map<int, String> labels;
  final Map<int, String> descriptions;
  final Uint8List? originalImage;
  int get count => centers.length;
  String nameOf(int region) => labels[region] ?? 'Unidentified part $region';

  // Negative values represent a boundary, and zero is exterior.
  int hit(int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return 0;
    final index = y * width + x;
    return lines[index] == 0 ? regions[index] : -1;
  }
}
