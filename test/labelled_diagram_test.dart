import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/labelled_diagram.dart';

void main() {
  test('crops page margins and names an inline and an external label', () {
    const width = 640;
    const height = 480;
    final gray = Uint8List(width * height)..fillRange(0, width * height, 255);
    void stroke(int x, int y, int right, int bottom) {
      for (var row = y; row < bottom; row++) {
        gray.fillRange(row * width + x, row * width + right, 0);
      }
    }

    stroke(180, 150, 380, 154);
    stroke(180, 346, 380, 350);
    stroke(180, 150, 184, 350);
    stroke(376, 150, 380, 350);
    stroke(240, 210, 320, 214);
    stroke(240, 276, 320, 280);
    stroke(240, 210, 244, 280);
    stroke(316, 210, 320, 280);
    stroke(352, 298, 428, 302);

    const words = <PrintedLabel>[
      (text: 'Nucleus', left: 255, top: 232, right: 304, bottom: 252),
      (text: 'Cytoplasm', left: 432, top: 289, right: 505, bottom: 311),
      (text: 'Figure 1', left: 245, top: 410, right: 305, bottom: 430),
    ];
    for (final word in words) {
      stroke(word.left, word.top, word.right, word.bottom);
    }
    final map = processLabelledDiagram((
      width: width,
      height: height,
      gray: gray,
      words: words,
      captions: words,
    ));
    expect(map.count, 2);
    expect(map.width, lessThan(300));
    expect(map.height, lessThan(300));
    expect(map.labels.values, unorderedEquals(['Nucleus', 'Cytoplasm']));
    expect(map.labels.values, isNot(contains('Figure 1')));
  });
}
