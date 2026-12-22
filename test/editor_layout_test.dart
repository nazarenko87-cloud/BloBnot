import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Notes open for reading; tests that look at the editor switch to it.
Future<void> editMode(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Edit (Ctrl+E)'));
  await tester.pump();
}

void main() {
  late Directory tmp;
  late VaultController controller;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_layout');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    final body = StringBuffer('# Long\n');
    for (var i = 1; i <= 300; i++) {
      body.writeln('Line $i with some text that is long enough to read.');
    }
    File('${tmp.path}/Long.md').writeAsStringSync(body.toString());
    controller = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await controller.openVault(tmp.path);
  });

  tearDown(() async {
    controller.dispose();
    AppSettings.overrideFile = null;
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle.
    }
  });

  testWidgets('the line numbers run as tall as the text beside them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    controller.select(controller.notes.single);
    await tester.pump();
    await tester.pump();
    await editMode(tester);
    await tester.pump();

    final editor = find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text.startsWith('# Long'),
    );
    final gutter = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == 44 && (w.height ?? 0) > 0,
    );
    expect(gutter, findsOneWidget);
    // The last line's number sits at the bottom of the text: same height,
    // give or take the last row's padding.
    final textHeight = tester.getSize(editor).height;
    expect(
      tester.getSize(gutter).height,
      closeTo(textHeight, textHeight * 0.05),
    );
  });

  testWidgets('a long note is kept out of the accessibility tree', (
    tester,
  ) async {
    await tester.runAsync(() async {
      File(
        '${tmp.path}/Huge.md',
      ).writeAsStringSync('# Huge\n${'some words ' * 5000}');
      await controller.reload();
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );

    bool excluded() => tester
        .widget<ExcludeSemantics>(
          find
              .ancestor(
                of: find.byType(EditableText),
                matching: find.byType(ExcludeSemantics),
              )
              .first,
        )
        .excluding;

    controller.select(controller.notes.firstWhere((n) => n.title == 'Long'));
    await tester.pump();
    await editMode(tester);
    expect(excluded(), isFalse);

    controller.select(controller.notes.firstWhere((n) => n.title == 'Huge'));
    await tester.pump();
    await editMode(tester);
    expect(excluded(), isTrue);
  });

  testWidgets('a very long note appears at once and its text a frame later', (
    tester,
  ) async {
    await tester.runAsync(() async {
      File(
        '${tmp.path}/Big.md',
      ).writeAsStringSync('# Big\n${'word word word\n\n' * 10000}');
      await controller.reload();
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    controller.select(controller.notes.firstWhere((n) => n.title == 'Long'));
    await tester.pump();
    controller.select(controller.notes.firstWhere((n) => n.title == 'Big'));
    await tester.pump();
    // First frame: the spinner, no text yet.
    expect(find.byKey(const Key('note-loading')), findsOneWidget);
    await tester.pump();
    expect(find.byKey(const Key('note-loading')), findsNothing);
    await editMode(tester);
    final editor = find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text.startsWith('# Big'),
    );
    expect(editor, findsOneWidget);
    // A short note is never deferred.
    controller.select(controller.notes.firstWhere((n) => n.title == 'Long'));
    await tester.pump();
    expect(find.byKey(const Key('note-loading')), findsNothing);
  });

  testWidgets('a note opens for reading, with the editor one click away', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    controller.select(controller.notes.single);
    await tester.pump();
    await tester.pump();
    final editor = find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text.startsWith('# Long'),
    );
    expect(editor, findsNothing);
    await editMode(tester);
    expect(editor, findsOneWidget);
  });
}
