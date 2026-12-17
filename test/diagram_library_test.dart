import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show Uint16List;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/diagram.dart';
import 'package:vibrograph/diagram_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'saved diagrams restore the map, printed names, and AI provenance',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'vibrograph_test',
      );
      const channel = MethodChannel('vibrograph/library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });
      final library = DiagramLibrary();
      final map = Diagram(
        3,
        1,
        Uint8List.fromList([0, 1, 0]),
        Uint16List.fromList([1, 0, 2]),
        const [Point(0, 0), Point(2, 0)],
        false,
        labels: const {1: 'Nucleus'},
        suggestions: const {2: 'Cytoplasm'},
        printedLabels: const ['Nucleus', 'Cell membrane'],
      );
      await library.save('Animal cell', map);
      final files = await library.entries();
      expect(files, hasLength(1));
      expect(library.titleOf(files.single), 'Animal cell');
      final saved = await library.read(files.single);
      expect(saved.diagram.hit(1, 0), -1);
      expect(saved.diagram.nameOf(1), 'Nucleus');
      expect(saved.diagram.nameOf(2), 'Possible Cytoplasm');
      expect(saved.diagram.printedLabels, ['Nucleus', 'Cell membrane']);
    },
  );
}
