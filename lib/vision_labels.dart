import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'diagram.dart';
import 'vision_geometry.dart';

const _enabled = bool.fromEnvironment('VIBROGRAPH_VISION');
const _channel = MethodChannel('vibrograph/vision');
typedef VisionScan = ({List<VisionPart> parts, String? note});

Future<String?> visionStatus() async =>
    _enabled ? _channel.invokeMethod<String>('status') : null;

Future<void> downloadVisionModel() async {
  await _channel.invokeMethod<bool>('download');
}

Future<VisionScan> detectVisionParts(
  ui.Image source, {
  VoidCallback? onStart,
}) async {
  try {
    if (await visionStatus() != 'ready')
      return (parts: const <VisionPart>[], note: null);
    onStart?.call();
    final image = await _render(source);
    final result = await _channel.invokeMethod<String>('identify', {
      'image': image,
      'prompt':
          'Look at the original textbook image. Identify up to eight visible '
          'parts of the diagram, using the printed labels when present. '
          'Ignore captions and surrounding page text. Output only one JSON object: '
          '{"parts":[{"name":"nucleus","point":[450,380],"box":[350,300,550,470]}]}. '
          'Use integer coordinates from 0 to 1000 across the entire image, '
          'x from left to right and y from top to bottom. Box is left, top, right, '
          'bottom. The point must be inside the pictured part, away from lines '
          'and printed text. Give evidence-based English names. Omit uncertain parts.',
    });
    final parts = decodeVisionParts(result);
    return (
      parts: parts,
      note: parts.isEmpty
          ? 'The vision model returned no usable locations'
          : null,
    );
  } on PlatformException catch (error) {
    debugPrint('Vision location pass failed: ${error.code}');
    return (
      parts: const <VisionPart>[],
      note: 'AI location detection did not finish',
    );
  } on FormatException {
    return (
      parts: const <VisionPart>[],
      note: 'The vision model returned no usable locations',
    );
  }
}

Future<Diagram> verifyVisionParts(
  Diagram map,
  ui.Image source,
  VisionScan scan, {
  VoidCallback? onStart,
}) async {
  if (scan.parts.isEmpty) {
    return scan.note == null
        ? map
        : map.withSuggestions(const {}, note: scan.note);
  }
  final matches = matchVisionParts(
    map,
    scan.parts,
    source.width,
    source.height,
  );
  if (matches.isEmpty) {
    return map.withSuggestions(
      const {},
      note: map.count == map.labels.length && map.count > 0
          ? null
          : 'The AI locations did not match a closed contour',
    );
  }
  const unresolved = 'The vision model did not verify any contour labels';
  try {
    onStart?.call();
    final image = await _render(source, map: map, ids: matches.keys.toSet());
    final labels = {
      for (final entry in matches.entries) '${entry.key}': entry.value.name,
    };
    final result = await _channel.invokeMethod<String>('identify', {
      'image': image,
      'prompt':
          'The image shows the original diagram. Red strokes are detected '
          'contours and numbered tags mark specific interiors. Check the proposed '
          'part name for each numbered contour: ${jsonEncode(labels)}. Accept a '
          'number only if its mark is inside the named part and its red contour '
          'follows the visible boundary. Reject merged, split, unrelated, or '
          'uncertain regions. Return only JSON, for example {"accepted":[2,4]}.',
    });
    final accepted = visionJson(result)['accepted'];
    if (accepted is! List)
      throw const FormatException('Missing accepted regions');
    final names = <int, String>{
      for (final id in accepted.whereType<int>().toSet())
        if (matches[id] case final part?) id: part.name,
    };
    return map.withSuggestions(
      Map.unmodifiable(names),
      note: names.isEmpty ? unresolved : null,
    );
  } on PlatformException catch (error) {
    debugPrint('Vision contour verification failed: ${error.code}');
    return map.withSuggestions(
      const {},
      note: 'AI contour verification did not finish',
    );
  } on FormatException {
    return map.withSuggestions(const {}, note: unresolved);
  }
}

Future<Uint8List> _render(
  ui.Image source, {
  Diagram? map,
  Set<int> ids = const {},
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final crop = map == null
      ? ui.Rect.fromLTWH(
          0,
          0,
          source.width.toDouble(),
          source.height.toDouble(),
        )
      : ui.Rect.fromLTWH(
          map.cropLeft.toDouble(),
          map.cropTop.toDouble(),
          map.width.toDouble(),
          map.height.toDouble(),
        );
  final scale = 432 / math.max(crop.width, crop.height);
  final width = (scale * crop.width).ceil();
  final height = (scale * crop.height).ceil();
  final rect = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  canvas.drawImageRect(
    source,
    crop,
    rect,
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  ui.Image? overlay;
  if (map != null) {
    final pixels = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      final row = (y * map.height ~/ height) * map.width;
      for (var x = 0; x < width; x++) {
        if (map.lines[row + x * map.width ~/ width] == 0) continue;
        final offset = (y * width + x) * 4;
        pixels[offset] = 112;
        pixels[offset + 3] = 125;
      }
    }
    final ready = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
      ready.complete,
    );
    overlay = await ready.future;
    canvas.drawImage(overlay, ui.Offset.zero, ui.Paint());
    for (final id in ids) {
      final point = map.centers[id - 1];
      final mark = TextPainter(
        text: TextSpan(
          text: '$id',
          style: const TextStyle(
            color: ui.Color(0xffffffff),
            backgroundColor: ui.Color(0xffbe2626),
            fontSize: 15,
            fontWeight: ui.FontWeight.bold,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      mark.paint(
        canvas,
        ui.Offset(
          point.x * width / map.width - mark.width / 2,
          point.y * height / map.height - mark.height / 2,
        ),
      );
      mark.dispose();
    }
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      return Uint8List.sublistView(
        (await image.toByteData(format: ui.ImageByteFormat.png))!,
      );
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
    overlay?.dispose();
  }
}
