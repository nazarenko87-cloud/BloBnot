import 'dart:convert';
import 'dart:io';

import 'package:blobnot/l10n/tr.dart';
import 'package:blobnot/main.dart';
import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/ui/note_dialogs.dart';
import 'package:blobnot/ui/shelf_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// The window around the notes: the trash, due reminders, column widths and
/// the language of the interface.
void main() {
  late Directory dir;
  late VaultController controller;

  Future<void> pumpWith(
    WidgetTester tester,
    Map<String, String> files, {
    Widget? home,
  }) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('blobnot_window');
      AppSettings.overrideFile = File('${dir.path}/app/app.json');
      for (final e in files.entries) {
        File('${dir.path}/${e.key}')
          ..createSync(recursive: true)
          ..writeAsStringSync(e.value);
      }
      controller = VaultController(
        passwordStore: PasswordStore(file: File('${dir.path}/pw.json')),
      );
      await controller.openVault('${dir.path}/vault');
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider(create: (_) => ExternalFilesController()),
        ],
        child: home ?? const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pump();
  }

  /// Lets file work started by a tap finish, then draws the result. Every
  /// step of that work needs both real time and a frame to go on.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> cleanUp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    appLanguage = 'en';
    await tester.runAsync(() async {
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

  List<String> titles() => [for (final n in controller.notes) n.title];

  testWidgets('a deleted note can be taken back from the snack bar', (
    tester,
  ) async {
    await pumpWith(tester, {
      'vault/Work/Plan.md': '# Plan\nbody',
      'vault/Other.md': '# Other',
    });
    final context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(
      () => deleteNote(
        context,
        controller.notes.firstWhere((n) => n.title == 'Plan'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(titles(), ['Other']);
    expect(File('${dir.path}/vault/.trash/Plan.md').existsSync(), isTrue);

    await tester.runAsync(() async {
      await tester.tap(find.text('Undo'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(titles(), containsAll(['Other', 'Plan']));
    expect(controller.current?.title, 'Plan');
    expect(File('${dir.path}/vault/Work/Plan.md').existsSync(), isTrue);
    await cleanUp(tester);
  });

  testWidgets('the trash deletes for good only after a question', (
    tester,
  ) async {
    await pumpWith(tester, {
      'vault/A.md': '# A',
      'vault/.trash/Old.md': '# Old',
    });
    final old = File('${dir.path}/vault/.trash/Old.md');
    showArchiveDialog(
      tester.element(find.byType(Scaffold).first),
      trash: true,
    ).ignore();
    await settle(tester);
    expect(find.text('Old'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete forever'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(old.existsSync(), isTrue);

    await tester.tap(find.byTooltip('Delete forever'));
    await settle(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('confirm-delete-forever')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await settle(tester);
    expect(old.existsSync(), isFalse);
    expect(find.text('The trash is empty.'), findsOneWidget);
    await cleanUp(tester);
  });

  testWidgets('a due reminder can be put off or open its note', (tester) async {
    await pumpWith(tester, {'vault/A.md': '# A\ntext', 'vault/B.md': '# B\nx'});
    controller.select(controller.notes.firstWhere((n) => n.title == 'A'));
    Future<void> fire() async {
      await tester.runAsync(
        () => controller.setReminder(
          'B',
          DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      controller.checkDueRemindersForTest();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await fire();
    expect(find.text('Reminder is due.'), findsOneWidget);
    await tester.tap(find.text('1 hour'));
    await settle(tester);
    expect(find.text('Reminder is due.'), findsNothing);
    final next = controller.reminderFor('B')!.difference(DateTime.now());
    expect(next.inMinutes, inInclusiveRange(58, 60));

    await fire();
    await tester.tap(find.text('Open note'));
    await settle(tester);
    expect(controller.current?.title, 'B');
    expect(controller.reminderFor('B'), isNull);
    await cleanUp(tester);
  });

  testWidgets('a dragged column keeps its width for the next start', (
    tester,
  ) async {
    await pumpWith(tester, {'vault/A.md': '# A\ntext'});
    final list = find.byKey(const Key('notes-column-list'));
    final before = tester.getSize(list).width;
    await tester.drag(
      find.byKey(const Key('resize-notes')),
      const Offset(80, 0),
    );
    await tester.pump();
    expect(tester.getSize(list).width, greaterThan(before + 40));
    await settle(tester);
    final saved = jsonDecode(
      File('${dir.path}/app/pane.json').readAsStringSync(),
    );
    expect(
      ((saved as Map)['widths'] as Map)['notes'],
      greaterThan(before + 40),
    );
    await cleanUp(tester);
  });

  testWidgets('a change elsewhere does not build the open note again', (
    tester,
  ) async {
    await pumpWith(tester, {
      for (var i = 0; i < 12; i++) 'vault/Folder/N$i.md': '# N$i\ntext #tag$i',
      'vault/A.md': '# A\nsome **text**',
      'vault/settings.json': '{"layout":"horizontal"}',
    }, home: const BloBnotApp());
    controller.select(controller.notes.firstWhere((n) => n.title == 'A'));
    await settle(tester);
    expect(find.byType(MarkdownBody), findsOneWidget);

    var builds = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is MarkdownBody) builds++;
    };
    try {
      for (var i = 0; i < 3; i++) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        controller.notifyListeners();
        await tester.pump();
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(builds, 0);
    await cleanUp(tester);
  });

  testWidgets('changing the language redraws the open window', (tester) async {
    await pumpWith(tester, {
      'vault/A.md': '# A\ntext',
      'vault/settings.json': '{"layout":"columns","language":"en"}',
    }, home: const BloBnotApp());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Hot tasks'), findsOneWidget);
    await tester.runAsync(() => controller.setTheme(language: 'ru'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Горячие задачи'), findsOneWidget);
    expect(find.text('Hot tasks'), findsNothing);
    await tester.runAsync(() => controller.setTheme(language: 'uk'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Гарячі завдання'), findsOneWidget);
    final kept = jsonDecode(
      File('${dir.path}/vault/settings.json').readAsStringSync(),
    );
    expect((kept as Map)['language'], 'uk');
    await cleanUp(tester);
  });
}
