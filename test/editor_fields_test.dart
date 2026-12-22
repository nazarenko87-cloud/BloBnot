import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory dir;
  late VaultController controller;

  Future<void> pumpWith(WidgetTester tester, String body) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('blobnot_fields');
      AppSettings.overrideFile = File('${dir.path}/app.json');
      File('${dir.path}/Report.md').writeAsStringSync(body);
      controller = VaultController(
        passwordStore: PasswordStore(file: File('${dir.path}/pw.json')),
      );
      await controller.openVault(dir.path);
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pump();
  }

  Future<void> cleanUp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      // Let the pending save land before the folder is deleted — dispose()
      // alone starts it without waiting.
      await controller.reload();
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      AppSettings.overrideFile = null;
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold a handle.
      }
    });
  }

  testWidgets('the Fields button opens a block at the top of the note', (
    tester,
  ) async {
    await pumpWith(tester, '# Report\ntext');
    // The formatting buttons are there only while writing.
    expect(find.byTooltip('Add a field (shows in Table)'), findsNothing);
    await tester.tap(find.byTooltip('Edit (Ctrl+E)'));
    await tester.pump();
    await tester.tap(find.byTooltip('Add a field (shows in Table)'));
    await tester.pump();
    expect(controller.current!.body, '---\n\n---\n# Report\ntext');

    // A second press adds another line inside the same block.
    await tester.tap(find.byTooltip('Add a field (shows in Table)'));
    await tester.pump();
    expect(controller.current!.body, '---\n\n\n---\n# Report\ntext');
    await cleanUp(tester);
  });

  testWidgets('the preview shows fields as a card, not raw lines', (
    tester,
  ) async {
    await pumpWith(
      tester,
      '---\nmanager: Oleg\nstatus: needs fixes\n---\n# Report\n- [ ] item',
    );
    await tester.tap(find.byTooltip('Read (Ctrl+E)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('properties-card')), findsOneWidget);
    expect(find.text('manager'), findsOneWidget);
    expect(find.text('needs fixes'), findsOneWidget);
    // The fence lines are not rendered as text.
    expect(find.textContaining('status: needs fixes'), findsNothing);
    await cleanUp(tester);
  });

  testWidgets('preview text copies across paragraphs; checkboxes still tick', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpWith(tester, '# Report\nFirst part.\n\nSecond part.\n- [ ] item');
    await tester.tap(find.byTooltip('Read (Ctrl+E)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('preview-selection')), findsOneWidget);

    // The box is the first glyph of the item's line ("☐ item").
    final box = find.textContaining('☐', findRichText: true);
    await tester.tapAt(tester.getTopLeft(box) + const Offset(5, 8));
    await tester.pumpAndSettle();
    expect(controller.current!.body, endsWith('- [x] item'));

    await tester.tapAt(
      tester.getCenter(
        // The notes column shows the same first line; take the preview's.
        find.descendant(
          of: find.byKey(const Key('preview-selection')),
          matching: find.textContaining('First', findRichText: true),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(copied, contains('First part.'));
    expect(copied, contains('Second part.'));
    await cleanUp(tester);
  });

  group('copying from the preview', () {
    String? copied;

    setUp(() => copied = null);

    Future<void> openPreview(WidgetTester tester, String body) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpWith(tester, body);
      await tester.tap(find.byTooltip('Read (Ctrl+E)'));
      await tester.pumpAndSettle();
    }

    Finder inPreview(String text) => find
        .descendant(
          of: find.byKey(const Key('preview-selection')),
          matching: find.textContaining(text, findRichText: true),
        )
        .first;

    Future<void> dragAndCopy(
      WidgetTester tester,
      String from,
      String to,
    ) async {
      final start = tester.getTopLeft(inPreview(from)) + const Offset(2, 6);
      final end = tester.getBottomRight(inPreview(to)) - const Offset(2, 4);
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(Offset.lerp(start, end, 0.5)!);
      await tester.pump();
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    const table =
        '# T\nBefore table.\n\n| Model | Key feature |\n|---|---|\n'
        '| Mini 2 | Narrower width; wide colour variety |\n'
        '| Mini 1 | Compact length |\n| Mini 3 | Compact but bright |\n'
        '\nAfter table.';

    testWidgets('a table copies as cells and rows, text around it as lines', (
      tester,
    ) async {
      await openPreview(tester, table);
      await dragAndCopy(tester, 'Before', 'Mini 1');
      expect(
        copied,
        'Before table.\nModel\tKey feature\n'
        'Mini 2\tNarrower width; wide colour variety\nMini 1',
      );
      await dragAndCopy(tester, 'Mini 1', 'After');
      expect(
        copied,
        'Mini 1\tCompact length\nMini 3\tCompact but bright\nAfter table.',
      );
      await cleanUp(tester);
    });

    testWidgets('a selection starts in the cell where the drag starts', (
      tester,
    ) async {
      await openPreview(tester, table);
      // A two-line cell beside a one-line one: the start used to jump back
      // to the row's first cell.
      await dragAndCopy(tester, 'Narrower', 'Mini 3');
      expect(
        copied,
        'Narrower width; wide colour variety\nMini 1\tCompact length\nMini 3',
      );
      await cleanUp(tester);
    });

    testWidgets('a table inside a list item, with bold in a cell', (
      tester,
    ) async {
      await openPreview(
        tester,
        '# P\n1. Codes:\n\n   | Item | Was | Now |\n   |---|---|---|\n'
        '   | Strip S-TYPE 60 | A2001 | **A2005** new |\n',
      );
      await dragAndCopy(tester, 'Item', 'A2005');
      expect(copied, contains('Item\tWas\tNow\n'));
      expect(copied, contains('Strip S-TYPE 60\tA2001\tA2005'));
      await cleanUp(tester);
    });

    testWidgets('the copy button on a table copies it for Excel', (
      tester,
    ) async {
      await openPreview(tester, table);
      expect(find.byKey(const Key('copy-table')), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(inPreview('Mini 1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('copy-table')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy for Excel'));
      await tester.pumpAndSettle();
      expect(
        copied,
        'Model\tKey feature\nMini 2\tNarrower width; wide colour variety\n'
        'Mini 1\tCompact length\nMini 3\tCompact but bright',
      );
      await cleanUp(tester);
    });

    testWidgets('callouts are drawn and code has a copy button', (
      tester,
    ) async {
      await openPreview(
        tester,
        '> [!WARNING]\n> Careful here\n\n```\nsku A2005\n```\n',
      );
      expect(find.text('Warning'), findsOneWidget);
      expect(find.textContaining('[!'), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(inPreview('sku A2005')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('copy-code')));
      await tester.pumpAndSettle();
      expect(copied, 'sku A2005');
      await cleanUp(tester);
    });

    testWidgets('a selection survives the window redrawing around it', (
      tester,
    ) async {
      await openPreview(tester, table);
      await dragAndCopy(tester, 'Mini 2', 'Compact length');
      final first = copied;
      // Anything that makes the app redraw: here, pinning the note.
      await tester.runAsync(
        () => controller.togglePin(controller.current!.title),
      );
      await tester.pumpAndSettle();
      copied = null;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(copied, first);
      await cleanUp(tester);
    });

    testWidgets('Ctrl+A copies a note longer than the screen, end included', (
      tester,
    ) async {
      final body = StringBuffer('# Long\n');
      for (var i = 1; i <= 120; i++) {
        body.writeln('\nParagraph number $i of the long note.');
      }
      await openPreview(tester, body.toString());
      await tester.tapAt(tester.getCenter(inPreview('Paragraph number 1 ')));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(copied, startsWith('Long\nParagraph number 1 of'));
      expect(copied, endsWith('Paragraph number 120 of the long note.'));
      await cleanUp(tester);
    });
  });
}
