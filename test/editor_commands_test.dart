import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/utils/note_sections.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Reading, writing, links, "find in note" and the window's shortcuts, in
/// the whole window.
void main() {
  late Directory dir;
  late VaultController controller;
  late ExternalFilesController files;

  Future<void> pumpWith(WidgetTester tester, Map<String, String> notes) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('blobnot_commands');
      AppSettings.overrideFile = File('${dir.path}/app.json');
      for (final e in notes.entries) {
        File('${dir.path}/${e.key}.md').writeAsStringSync(e.value);
      }
      controller = VaultController(
        passwordStore: PasswordStore(file: File('${dir.path}/pw.json')),
      );
      await controller.openVault(dir.path);
    });
    files = ExternalFilesController();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider.value(value: files),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pump();
  }

  Future<void> cleanUp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await controller.flushPendingSave();
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      AppSettings.overrideFile = null;
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold a handle.
      }
    });
  }

  Future<void> open(WidgetTester tester, String title) async {
    controller.select(controller.notes.firstWhere((n) => n.title == title));
    await tester.pump();
    await tester.pump();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool ctrl = true,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
  }

  final body = find.byWidgetPredicate(
    (w) => w is TextField && w.maxLines == null,
  );
  TextEditingController text(WidgetTester tester) =>
      tester.widget<TextField>(body).controller!;
  Finder inPreview(String words) => find
      .descendant(
        of: find.byKey(const Key('preview-selection')),
        matching: find.textContaining(words, findRichText: true),
      )
      .first;

  testWidgets('Ctrl+E goes to writing and back', (tester) async {
    await pumpWith(tester, {'A': '# A\nsome text'});
    await open(tester, 'A');
    expect(body, findsNothing);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(body, findsOneWidget);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(body, findsNothing);
    await cleanUp(tester);
  });

  testWidgets('a note with nothing but its title opens for writing', (
    tester,
  ) async {
    await pumpWith(tester, {'A': '# A\nsome text', 'Blank': '# Blank\n\n'});
    await open(tester, 'Blank');
    expect(body, findsOneWidget);
    await open(tester, 'A');
    expect(body, findsNothing);
    await cleanUp(tester);
  });

  testWidgets('undo never brings back the text of another note', (
    tester,
  ) async {
    await pumpWith(tester, {'A': '# A\nfirst', 'B': '# B\nsecond'});
    await open(tester, 'A');
    await press(tester, LogicalKeyboardKey.keyE);
    await tester.enterText(body, '# A\nfirst, changed');
    // Long enough for an undo step, not for the save (it would start on the
    // test's clock and never finish).
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(controller.flushPendingSave);
    await open(tester, 'B');
    await press(tester, LogicalKeyboardKey.keyE);
    await tester.tap(body);
    await tester.pump(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.keyZ);
    await press(tester, LogicalKeyboardKey.keyZ);
    expect(text(tester).text, '# B\nsecond');
    expect(controller.current!.body, '# B\nsecond');
    await cleanUp(tester);
  });

  testWidgets('a double click in the reading view edits that very place', (
    tester,
  ) async {
    await pumpWith(tester, {
      'A': '# A\n\nFirst paragraph.\n\nThe **second** paragraph here.',
    });
    await open(tester, 'A');
    final box = tester.getTopLeft(inPreview('paragraph here'));
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(
        box + const Offset(4, 8),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(body, findsOneWidget);
    final value = text(tester);
    expect(
      value.selection.start,
      closeTo(value.text.indexOf('The **second**'), 2),
    );
    await cleanUp(tester);
  });

  testWidgets('a wiki link opens its note, or offers to make it', (
    tester,
  ) async {
    await pumpWith(tester, {
      'A': '# A\n\n[[Beta notes|see there]]\n\n[[Gamma]]',
      'Beta notes': '# Beta notes\ntext',
    });
    await open(tester, 'A');
    await tester.tapAt(
      tester.getTopLeft(inPreview('Gamma')) + const Offset(8, 8),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('There is no note "Gamma" yet'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(
      tester.getTopLeft(inPreview('see there')) + const Offset(8, 8),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.current!.title, 'Beta notes');
    await cleanUp(tester);
  });

  testWidgets('find in note counts, steps through and replaces', (
    tester,
  ) async {
    await pumpWith(tester, {'A': '# A\nred green\nRED blue\nred'});
    await open(tester, 'A');
    await press(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byKey(const Key('find-field')), 'red');
    await tester.pump();
    String count() =>
        tester.widget<Text>(find.byKey(const Key('find-count'))).data!;
    expect(count(), '1 / 3');
    await press(tester, LogicalKeyboardKey.f3, ctrl: false);
    expect(count(), '2 / 3');
    expect(text(tester).selection.textInside(text(tester).text), 'RED');

    await press(tester, LogicalKeyboardKey.keyH);
    await tester.enterText(find.byKey(const Key('replace-field')), 'pink');
    await tester.tap(find.text('Replace'));
    await tester.pump();
    expect(controller.current!.body, '# A\nred green\npink blue\nred');
    await tester.tap(find.text('Replace all'));
    await tester.pump();
    expect(controller.current!.body, '# A\npink green\npink blue\npink');

    // It was opened while reading: closing it goes back to reading.
    await press(tester, LogicalKeyboardKey.escape, ctrl: false);
    expect(find.byKey(const Key('find-field')), findsNothing);
    expect(body, findsNothing);
    await cleanUp(tester);
  });

  testWidgets('a long note is edited by parts and saved whole', (tester) async {
    final whole = StringBuffer();
    for (var i = 1; i <= 6; i++) {
      whole.write('# Chapter $i\n');
      for (var l = 0; l < 200; l++) {
        whole.write('Line $l of chapter $i with a few more words in it.\n');
      }
    }
    final source = whole.toString();
    expect(source.length, greaterThan(kSectionAbove));
    await pumpWith(tester, {'Long': source, 'A': '# A\ntext'});
    await open(tester, 'Long');
    await press(tester, LogicalKeyboardKey.keyE);
    expect(find.byKey(const Key('part-bar')), findsOneWidget);
    expect(text(tester).text.length, lessThan(source.length ~/ 2));

    // Finding goes to the part that has it.
    await press(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(
      find.byKey(const Key('find-field')),
      'Line 7 of chapter 5',
    );
    await tester.pump();
    await tester.pump();
    expect(text(tester).text, contains('Line 7 of chapter 5'));
    expect(text(tester).text, isNot(contains('# Chapter 1\n')));

    // Typing there changes only that place of the whole text.
    final edited = text(
      tester,
    ).text.replaceFirst('Line 7 of chapter 5', 'EDITED');
    await tester.enterText(body, edited);
    await tester.pump();
    expect(
      controller.current!.body,
      source.replaceFirst('Line 7 of chapter 5', 'EDITED'),
    );
    // The next part starts where the shown one, now shorter, ends.
    await press(tester, LogicalKeyboardKey.escape, ctrl: false);
    await press(tester, LogicalKeyboardKey.keyE);
    if (body.evaluate().isEmpty) {
      await press(tester, LogicalKeyboardKey.keyE);
    }
    final before = text(tester).text;
    await tester.tap(find.byTooltip('Previous part'));
    await tester.pump();
    await tester.pump();
    expect(text(tester).text, isNot(before));
    expect(text(tester).text, startsWith('# Chapter'));
    await cleanUp(tester);
  });

  testWidgets('Ctrl+P finds a note by its text and goes to the place', (
    tester,
  ) async {
    await pumpWith(tester, {
      'A': '# A\nnothing here',
      'Prices': '# Prices\n\nStrip S-TYPE costs 12 per metre',
    });
    await open(tester, 'A');
    await press(tester, LogicalKeyboardKey.keyP);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const Key('search-field')),
      's-type costs',
    );
    await tester.pump();
    expect(find.byKey(const Key('search-hit-Prices')), findsOneWidget);
    expect(find.byKey(const Key('search-hit-A')), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.current!.title, 'Prices');
    expect(
      tester.widget<Text>(find.byKey(const Key('find-count'))).data,
      '1 / 1',
    );
    expect(
      text(tester).selection.textInside(text(tester).text),
      'S-TYPE costs',
    );
    await cleanUp(tester);
  });

  testWidgets('choosing a note takes the place of an outside file', (
    tester,
  ) async {
    await pumpWith(tester, {'A': '# A\ntext', 'B': '# B\ntext'});
    await open(tester, 'A');
    await tester.runAsync(() async {
      final outside = File('${dir.path}/outside.txt')
        ..writeAsStringSync('from outside');
      await files.open(outside.path);
    });
    await tester.pump();
    expect(find.text('from outside'), findsOneWidget);
    await open(tester, 'B');
    expect(find.text('from outside'), findsNothing);
    expect(find.text('outside.txt'), findsOneWidget, reason: 'its tab stays');
    await cleanUp(tester);
  });
}
