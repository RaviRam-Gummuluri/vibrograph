import 'dart:math' as math;
import 'dart:typed_data' show Uint16List;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/exploration/diagram.dart';
import 'package:vibrograph/exploration/explore_screen.dart';

void main() {
  testWidgets('drag feedback stops on lift and speech waits for a pause', (
    tester,
  ) async {
    final hapticCommands = <String>[];
    final speech = <String>[];
    const channel = MethodChannel('vibrograph/haptics');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      hapticCommands.add(
        call.method == 'mode' ? 'mode:${call.arguments}' : call.method,
      );
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final lines = Uint8List(10000);
    final regions = Uint16List(10000);
    for (var y = 0; y < 100; y++) {
      lines[y * 100 + 20] = 1;
      regions.fillRange(y * 100 + 21, y * 100 + 80, 1);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: ExploreScreen(
          diagram: Diagram(
            100,
            100,
            lines,
            regions,
            const [math.Point(50, 50)],
            descriptions: const {1: 'Full description of the first part.'},
          ),
          speak: (value) async {
            speech.add(value);
          },
          stopSpeech: () async {},
        ),
      ),
    );
    final surface = tester.getRect(
      find.bySemanticsLabel(
        'Diagram. With TalkBack, try dragging with two fingers or open Regions.',
      ),
    );
    final side = surface.shortestSide;
    Offset diagramX(double fraction) =>
        surface.center + Offset((fraction - 0.5) * side, 0);

    final touch = await tester.startGesture(diagramX(0.205));
    await touch.moveTo(diagramX(0.4));
    await tester.pump(const Duration(milliseconds: 400));
    await touch.moveTo(diagramX(0.6));
    await tester.pump(const Duration(milliseconds: 400));
    expect(speech, isEmpty);
    await tester.pump(const Duration(milliseconds: 160));
    expect(speech, ['Unidentified part 1']);
    await touch.up();
    await tester.pump();
    expect(hapticCommands.first, 'mode:-1');
    expect(hapticCommands, contains('region'));
    expect(hapticCommands.last, 'mode:0');
    await tester.tapAt(diagramX(0.5));
    await tester.tapAt(diagramX(0.5));
    await tester.pump();
    expect(
      speech.last,
      'Unidentified part 1. Full description of the first part.',
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(speech, hasLength(2));
  });
}
