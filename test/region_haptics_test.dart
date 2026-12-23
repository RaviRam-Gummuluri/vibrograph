import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/exploration/diagram.dart';
import 'package:vibrograph/exploration/region_haptics.dart';

void main() {
  test('regions pulse faster and stronger with depth, varying by part ID', () {
    const width = 14;
    const height = 7;
    final ids = Uint16List(width * height);
    for (var y = 0; y < height; y++) {
      ids.fillRange(y * width, y * width + 7, 1);
      ids.fillRange(y * width + 7, (y + 1) * width, 2);
    }
    final map = Diagram(width, height, Uint8List(ids.length), ids, const [
      Point(3, 3),
      Point(10, 3),
    ]);
    final depths = calculateRegionDepthBands(map);
    expect(depths[3 * width + 6], 0);
    expect(depths[3 * width + 7], 0);
    expect(depths[3 * width + 3], 2);
    expect(depths[3 * width + 10], 2);
    final near = pulseForRegion(1, 0);
    final deep = pulseForRegion(1, 2);
    expect(deep.cadenceMs, lessThan(near.cadenceMs));
    expect(deep.amplitude, greaterThan(near.amplitude));
    expect(pulseForRegion(2, 0), isNot(near));
  });
}
