import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/diagram.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a thick outline does not turn its dark center into another region', () {
    const size = 300;
    final gray = Uint8List(size * size)..fillRange(0, size * size, 255);
    for (var y = 70; y < 230; y++) {
      for (var x = 70; x < 230; x++) {
        if (x < 95 || x >= 205 || y < 95 || y >= 205) {
          gray[y * size + x] = 0;
        }
      }
    }
    final diagram = processDiagram((width: size, height: size, gray: gray));
    expect(diagram.count, 1);
    expect(diagram.hit(150, 82), -1);
    expect(diagram.hit(150, 150), 1);
  });
  test('demo page has three regions and distinct boundary hits', () async {
    final bytes = File('test/fixtures/three-shapes.png').readAsBytesSync();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = Uint8List.sublistView((await image.toByteData())!);
    final gray = Uint8List(image.width * image.height);
    for (var i = 0; i < gray.length; i++) {
      gray[i] = rgba[4 * i];
    }
    final map = processDiagram((
      width: image.width,
      height: image.height,
      gray: gray,
    ));
    image.dispose();
    codec.dispose();

    expect(map.count, 3);
    expect(map.tooDetailed, isFalse);
    expect(map.hit(180, 165), 1);
    expect(map.hit(590, 170), 2);
    expect(map.hit(380, 410), 3);
    expect(map.hit(180, 65), -1);
    expect(map.hit(10, 10), 0);
    expect(map.hit(-1, 65), 0);
  });

  test('a broken outline and blank background have no regions', () {
    const width = 160;
    const height = 120;
    final gray = Uint8List(width * height)..fillRange(0, width * height, 255);
    expect(processDiagram((width: width, height: height, gray: gray)).count, 0);
    for (var x = 25; x < 125; x++) {
      if (x < 65 || x > 85) gray[25 * width + x] = 0;
      gray[95 * width + x] = 0;
    }
    for (var y = 25; y <= 95; y++) {
      gray[y * width + 25] = 0;
      gray[y * width + 124] = 0;
    }
    expect(processDiagram((width: width, height: height, gray: gray)).count, 0);
  });
}
