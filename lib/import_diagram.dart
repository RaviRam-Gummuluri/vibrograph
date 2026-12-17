import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'diagram.dart';
import 'labelled_diagram.dart';
import 'vision_labels.dart';

Future<Diagram> importDiagram(
  Uint8List bytes, {
  bool useVision = false,
  VoidCallback? onVisionStart,
  VoidCallback? onVisionVerify,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = math.min(1.0, 1536 / math.max(width, height));
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  final ui.FrameInfo frame;
  try {
    frame = await codec.getNextFrame();
  } finally {
    codec.dispose();
  }

  final image = frame.image;
  final width = image.width;
  final height = image.height;
  final directory = await Directory.systemTemp.createTemp('vibrograph_');
  try {
    final scan = useVision
        ? await detectVisionParts(image, onStart: onVisionStart)
        : null;
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final file = await File(
      '${directory.path}/diagram.png',
    ).writeAsBytes(Uint8List.sublistView(png));
    final rgba = Uint8List.sublistView((await image.toByteData())!);
    final gray = Uint8List(width * height);
    for (var i = 0; i < gray.length; i++) {
      final p = i * 4;
      // rawRgba is premultiplied, so missing alpha is white paper.
      gray[i] =
          ((77 * rgba[p] + 150 * rgba[p + 1] + 29 * rgba[p + 2]) >> 8) +
          255 -
          rgba[p + 3];
    }

    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final words = <PrintedLabel>[];
    final captions = <PrintedLabel>[];
    try {
      final result = await recognizer.processImage(InputImage.fromFile(file));
      PrintedLabel box(String text, ui.Rect bounds) => (
        text: text,
        left: (bounds.left.floor() - 1).clamp(0, width),
        right: (bounds.right.ceil() + 1).clamp(0, width),
        top: (bounds.top.floor() - 1).clamp(0, height),
        bottom: (bounds.bottom.ceil() + 1).clamp(0, height),
      );
      for (final block in result.blocks) {
        for (final line in block.lines) {
          captions.add(box(line.text, line.boundingBox));
          for (final word in line.elements) {
            words.add(box(word.text, word.boundingBox));
          }
        }
      }
    } finally {
      await recognizer.close();
    }
    final map = await compute(processLabelledDiagram, (
      width: width,
      height: height,
      gray: gray,
      words: words,
      captions: captions
          .where(
            (label) => label.left < label.right && label.top < label.bottom,
          )
          .toList(),
    ));
    return scan == null
        ? map
        : await verifyVisionParts(map, image, scan, onStart: onVisionVerify);
  } finally {
    image.dispose();
    await directory.delete(recursive: true);
  }
}
