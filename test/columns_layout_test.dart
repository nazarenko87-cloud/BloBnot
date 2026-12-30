import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/dashboard.dart';
import 'package:blobnot/ui/editor_pane.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/ui/hot_tasks_view.dart';
import 'package:blobnot/ui/table_view.dart';
import 'package:blobnot/utils/note_snippet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory tmp;
  late VaultController controller;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_columns');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    File('${tmp.path}/Plan.md').writeAsStringSync(
      '# Plan\n\n- [ ] Call the **supplier** about [[Prices|prices]] #work',
    );
    Directory('${tmp.path}/Work').createSync();
    File('${tmp.path}/Work/Prices.md').writeAsStringSync(
      '---\nstatus: draft\n---\n# Prices\n\nModules 12 V, new list #work',
    );
    File('${tmp.path}/Work/Staff.md').writeAsStringSync('# Staff\n\nTeam');
    controller = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await controller.openVault(tmp.path);
  });

  tearDown(() async {
    controller.dispose();
    AppSettings.overrideFile = null;
    for (var i = 0; i < 10; i++) {
      try {
        await tmp.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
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
    await tester.pump();
  }

  Finder inNotesColumn(String text) => find.descendant(
    of: find.byKey(const Key('notes-column')),
    matching: find.text(text),
  );
  Finder inFolders(String text) => find.descendant(
    of: find.byKey(const Key('folders-pane')),
    matching: find.text(text),
  );

  test('three columns is the default layout', () {
    expect(const VaultSettings().layout, 'columns');
    // Every choice in Settings survives a restart.
    for (final name in ['columns', 'classic', 'horizontal']) {
      expect(VaultSettings.fromJson({'layout': name}).layout, name);
    }
    expect(VaultSettings.fromJson(const {}).layout, 'columns');
    expect(
      VaultSettings.fromJson(const {'layout': 'classic'}).layout,
      'classic',
    );
  });

  test('first line skips front matter, the title and Markdown marks', () {
    final plan = controller.notes.firstWhere((n) => n.title == 'Plan');
    final prices = controller.notes.firstWhere((n) => n.title == 'Prices');
    expect(firstLineOf(plan), 'Call the supplier about prices #work');
    expect(firstLineOf(prices), 'Modules 12 V, new list #work');
  });

  testWidgets('folders, tags and the notes column work together', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));

    // Left: the views, the folder with its count, the tag.
    expect(inFolders('All notes'), findsOneWidget);
    expect(inFolders('Work'), findsOneWidget);
    expect(inFolders('Root folder'), findsOneWidget);
    // Root folder sits above the folders.
    expect(
      tester.getTopLeft(inFolders('Root folder')).dy,
      lessThan(tester.getTopLeft(inFolders('Work')).dy),
    );
    // Tags start folded; the header opens them.
    expect(inFolders('work'), findsNothing);
    await tester.tap(find.byKey(const Key('tags-toggle')));
    await tester.pump();
    expect(inFolders('work'), findsOneWidget);
    // No rail, no tab strip in this layout.
    expect(find.byKey(const Key('rail')), findsNothing);

    // Middle: every note, each with its first line.
    expect(
      tester.widget<Text>(find.byKey(const Key('notes-column-title'))).data,
      'All notes',
    );
    expect(inNotesColumn('Plan'), findsOneWidget);
    expect(inNotesColumn('Staff'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('notes-column')),
        matching: find.textContaining('Modules 12 V'),
      ),
      findsOneWidget,
    );

    // Pick the folder: only its notes.
    await tester.tap(inFolders('Work'));
    await tester.pump();
    expect(inNotesColumn('Prices'), findsOneWidget);
    expect(inNotesColumn('Staff'), findsOneWidget);
    expect(inNotesColumn('Plan'), findsNothing);

    // Pick the tag: notes carrying it, across folders.
    await tester.tap(inFolders('work'));
    await tester.pump();
    expect(inNotesColumn('Plan'), findsOneWidget);
    expect(inNotesColumn('Prices'), findsOneWidget);
    expect(inNotesColumn('Staff'), findsNothing);

    // Opening a note puts it in the editor.
    await tester.tap(inNotesColumn('Prices'));
    await tester.pump();
    expect(controller.current?.title, 'Prices');

    // Table from the left column, then back to the notes.
    await tester.tap(inFolders('Table'));
    await tester.pump();
    expect(find.byKey(const Key('note-table')), findsOneWidget);
    await tester.tap(inFolders('All notes'));
    await tester.pump();
    expect(find.byKey(const Key('notes-column')), findsOneWidget);
  });

  testWidgets('a narrow window shows icons, then list and note in turn', (
    tester,
  ) async {
    await pumpApp(tester, const Size(900, 700));
    expect(find.byKey(const Key('rail')), findsNothing);
    expect(find.byKey(const Key('pane-expand')), findsNothing);
    expect(find.byKey(const Key('pane-new-note')), findsOneWidget);
    // The open note first; its back button brings the list.
    if (find.byKey(const Key('back-to-notes')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('back-to-notes')));
      await tester.pump();
    }
    expect(find.byKey(const Key('notes-column')), findsOneWidget);
    expect(find.byKey(const Key('back-to-notes')), findsNothing);

    await tester.tap(inNotesColumn('Prices'));
    await tester.pump();
    expect(find.byKey(const Key('notes-column')), findsNothing);
    await tester.tap(find.byKey(const Key('back-to-notes')));
    await tester.pump();
    expect(find.byKey(const Key('notes-column')), findsOneWidget);
  });

  testWidgets('the folders column collapses to icons and back', (tester) async {
    await pumpApp(tester, const Size(1400, 900));
    await tester.tap(find.byKey(const Key('pane-collapse')));
    await tester.pump();
    expect(inFolders('All notes'), findsNothing);
    expect(find.byTooltip('All notes (3)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pane-expand')));
    await tester.pump();
    expect(inFolders('All notes'), findsOneWidget);
  });

  testWidgets('the horizontal layout: a top bar and a tree of folders', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1500, 900));
    await tester.runAsync(() => controller.setTheme(layout: 'horizontal'));
    await tester.pump();
    final bar = find.byKey(const Key('top-bar'));
    Finder inBar(String t) => find.descendant(of: bar, matching: find.text(t));
    expect(bar, findsOneWidget);
    expect(inBar('Notes'), findsOneWidget);
    // No separate notes column: the notes sit under their folders.
    expect(find.byKey(const Key('notes-column')), findsNothing);
    expect(inFolders('Work'), findsOneWidget);
    expect(inFolders('# work'), findsOneWidget);

    // Folders start folded, apart from the open note's folder.
    controller.select(controller.notes.firstWhere((n) => n.title == 'Plan'));
    await tester.pump();
    expect(inFolders('Staff'), findsNothing);
    await tester.tap(inFolders('Work'));
    await tester.pump();
    expect(inFolders('Staff'), findsOneWidget);
    expect(inFolders('Prices'), findsOneWidget);
    await tester.tap(inFolders('Staff'));
    await tester.pump();
    expect(controller.current?.title, 'Staff');
    await tester.tap(inFolders('Work'));
    await tester.pump();
    expect(inFolders('Staff'), findsNothing);

    // A tag shows its notes above the folders.
    await tester.tap(inFolders('# work'));
    await tester.pump();
    expect(inFolders('Prices'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tree-clear-tag')));
    await tester.pump();
    expect(inFolders('Prices'), findsNothing);

    await tester.tap(inBar('Table'));
    await tester.pump();
    expect(find.byKey(const Key('note-table')), findsOneWidget);
  });

  testWidgets('choosing Classic in the settings switches the layout', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await tester.runAsync(() => controller.setTheme(layout: 'classic'));
    await tester.pump();
    expect(find.byKey(const Key('rail')), findsOneWidget);
    expect(find.byKey(const Key('folders-pane')), findsNothing);
  });

  testWidgets('a note clicked in the tree opens from every view', (
    tester,
  ) async {
    await tester.runAsync(() => controller.setTheme(layout: 'horizontal'));
    await pumpApp(tester, const Size(1500, 900));
    await tester.tap(inFolders('Work'));
    await tester.pump();

    Finder inBar(Finder matching) => find.descendant(
      of: find.byKey(const Key('top-bar')),
      matching: matching,
    );
    final views = {
      'Hot tasks': (find.textContaining('Hot tasks'), HotTasksView),
      'Dashboard': (find.text('Dashboard'), DashboardView),
      'Table': (find.text('Table'), NoteTableView),
    };
    for (final MapEntry(key: name, value: (label, view)) in views.entries) {
      await tester.tap(inBar(label));
      await tester.pump();
      expect(find.byType(view), findsOneWidget, reason: name);

      await tester.tap(inFolders('Staff'));
      await tester.pump();
      expect(controller.current?.title, 'Staff', reason: name);
      expect(find.byType(view), findsNothing, reason: name);
      expect(find.byType(EditorPane), findsOneWidget, reason: name);
    }
  });

  testWidgets('the top bar refreshes notes changed on disk', (tester) async {
    await tester.runAsync(() => controller.setTheme(layout: 'horizontal'));
    await pumpApp(tester, const Size(1500, 900));
    File(
      '${tmp.path}/Outside.md',
    ).writeAsStringSync('# Outside\n\nby another PC');

    final button = find.byKey(const Key('bar-refresh'));
    expect(
      find.descendant(of: button, matching: find.text('Refresh')),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      await tester.tap(button);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(controller.notes.map((n) => n.title), contains('Outside'));
    expect(find.text('Notes refreshed'), findsOneWidget);
  });

  testWidgets('the open task count stays when the bar loses its names', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await controller.setTheme(layout: 'horizontal');
      await controller.addHotTask('Call the supplier');
    });
    await pumpApp(tester, const Size(1040, 700));
    final hot = find.byKey(const Key('rail-hot'));
    expect(
      find.descendant(of: hot, matching: find.text('Hot tasks')),
      findsNothing,
    );
    expect(find.descendant(of: hot, matching: find.text('1')), findsOneWidget);
  });

  testWidgets('a pinned note is marked open in one place of the tree', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await controller.setTheme(layout: 'horizontal');
      await controller.togglePin('Prices');
    });
    controller.select(controller.notes.firstWhere((n) => n.title == 'Prices'));
    await pumpApp(tester, const Size(1400, 860));

    // The open note's title is the bolder one.
    List<bool> marks() => [
      for (final t in tester.widgetList<Text>(inFolders('Prices')))
        t.style?.fontWeight == FontWeight.w600,
    ];
    expect(marks(), [true, false]);

    await tester.tap(inFolders('Prices').last);
    await tester.pump();
    expect(marks(), [false, true]);
  });
}
