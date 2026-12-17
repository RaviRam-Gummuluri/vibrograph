import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/diagram.dart';
import 'package:vibrograph/vision_geometry.dart';

void main() {
  test('matches original image locations to cropped contours', () {
    final regions = Uint16List(50 * 50);
    for (var y = 10; y < 40; y++) {
      regions.fillRange(y * 50 + 10, y * 50 + 40, 1);
    }
    final diagram = Diagram(
      50,
      50,
      Uint8List(2500),
      regions,
      const [Point(25, 25)],
      false,
      cropLeft: 25,
      cropTop: 50,
    );
    final parts = decodeVisionParts(
      '{"parts":[{"name":"Nucleus","point":[250,375],"box":[175,300,325,450]},'
      '{"name":"Wrong coordinates","point":[800,900],"box":[700,800,950,990]},'
      '{"name":"Invalid","point":[40,90],"box":[10,10,100,1100]}]}',
    );
    expect(parts, hasLength(2));
    final matches = matchVisionParts(diagram, parts, 201, 201);
    expect(matches.keys, [1]);
    expect(matches[1]?.name, 'Nucleus');
  });
}
