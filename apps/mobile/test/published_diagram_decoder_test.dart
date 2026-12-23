import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/exploration/published_diagram_decoder.dart';

void main() {
  test(
    'published raster selections create curved interiors and boundaries',
    () {
      final bytes = File('assets/student/heart.v1.json').readAsBytesSync();
      final diagram = decodePublishedDiagram(bytes);
      expect(diagram.originalImage, isNotEmpty);
      expect(
        diagram.labels.values,
        containsAll(['Aorta', 'Left Ventricle', 'Right Ventricle']),
      );
      expect(diagram.lines, contains(1));
      for (final (index, point) in diagram.centers.indexed) {
        expect(diagram.hit(point.x, point.y), index + 1);
      }
      expect(
        diagram.descriptions.values.any((value) => value.contains('blood')),
        isTrue,
      );
    },
  );

  test('invalid raster runs are rejected before decoding', () {
    final bytes = Uint8List.fromList(
      utf8.encode(
        '{"version":1,"width":3,"height":3,"parts":[{"label":"A","selection":[7,10]}]}',
      ),
    );
    expect(() => decodePublishedDiagram(bytes), throwsFormatException);
  });
}
