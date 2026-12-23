import 'dart:math' as math;
import 'dart:typed_data';

import 'diagram.dart';

typedef RegionPulse = ({int cadenceMs, int amplitude});

RegionPulse pulseForRegion(int region, int depth) {
  // Neighboring labels get different base rhythms. Deeper bands are faster
  // and stronger. Keep the pulses long enough for typical phone motors.
  final pattern = (region - 1) % 7;
  return (
    cadenceMs: 370 + pattern * 19 - depth * 65,
    amplitude: 85 + pattern * 8 + depth * 47,
  );
}

Uint8List calculateRegionDepthBands(Diagram map) {
  final distance = Uint16List(map.regions.length);
  final bands = Uint8List(distance.length);
  final peak = Uint16List(map.count + 1);
  final width = map.width;
  for (var i = 0; i < distance.length; i++) {
    final id = map.regions[i];
    if (id == 0 || map.lines[i] != 0) continue;
    final x = i % width;
    final left = x == 0 || map.regions[i - 1] != id ? 0 : distance[i - 1];
    final up = i < width || map.regions[i - width] != id
        ? 0
        : distance[i - width];
    distance[i] = math.min(left, up) + 1;
  }
  for (var i = distance.length - 1; i >= 0; i--) {
    if (distance[i] == 0) continue;
    final id = map.regions[i];
    final x = i % width;
    final right = x == width - 1 || map.regions[i + 1] != id
        ? 0
        : distance[i + 1];
    final down = i + width >= distance.length || map.regions[i + width] != id
        ? 0
        : distance[i + width];
    final depth = math.min(distance[i], math.min(right, down) + 1);
    distance[i] = depth;
    peak[id] = math.max(peak[id], depth);
  }
  for (var i = 0; i < distance.length; i++) {
    final depth = distance[i];
    if (depth <= 1) continue;
    final maxDepth = peak[map.regions[i]];
    bands[i] = (2 * (depth - 1) / (maxDepth - 1)).round();
  }
  return bands;
}
