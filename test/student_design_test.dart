import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vibrograph/student/catalog.dart';
import 'package:vibrograph/student/catalogue_screen.dart';
import 'package:vibrograph/student/design.dart';
import 'package:vibrograph/student/setup.dart';

void main() {
  final raw =
      jsonDecode(File('assets/student/catalog.json').readAsStringSync()) as Map;
  final items = (raw['diagrams'] as List)
      .cast<Map<String, dynamic>>()
      .map(CatalogItem.new)
      .toList();

  testWidgets('setup supports real class and multiple subject choices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: studentTheme(),
        home: PackSetupScreen(
          items: items,
          initial: null,
          listen: () async => 'Class 7 Biology and Earth Science',
        ),
      ),
    );
    await tester.tap(find.text('Speak your setup'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Download 2 diagrams'), 250);
    expect(find.text('Download 2 diagrams'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalogue exposes real chapter and download status', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: studentTheme(),
        home: CatalogueScreen(
          items: items,
          initial: (grade: '10', subjects: ['Biology']),
          downloaded: (_) async => true,
          open: (_) async {},
          voiceSearch: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Human heart'), 200);
    expect(find.text('Life processes'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome renders on a narrow phone at enlarged text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: studentTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: WelcomeScreen(
          initial: null,
          say: (_) async {},
          setSpeed: (_) async {},
          listen: () async => null,
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Next: Class and subjects'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });
}
