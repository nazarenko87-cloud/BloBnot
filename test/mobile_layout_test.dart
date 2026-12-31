import 'dart:io';

import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/editor_pane.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/ui/mobile/mobile_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:blobnot/ui/tabler_icons.dart';

/// On a phone-width viewport HomePage is a Keep-style card list: notes open
/// on their own page with a back arrow, "+" writes a quick note, and the
/// drawer holds the other views and the project filters.
void main() {
  late Directory dir;
  late VaultController controller;

  Future<void> pumpPhone(WidgetTester tester) async {
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('blobnot_mobile');
      AppSettings.overrideFile = File('${dir.path}/app_settings.json');
      File('${dir.path}/Alpha.md').writeAsStringSync('# Alpha\nbody text');
      File('${dir.path}/Beta.md').writeAsStringSync('# Beta\nother text');
      Directory('${dir.path}/Work').createSync();
      File('${dir.path}/Work/Gamma.md').writeAsStringSync('# Gamma\nwork');
      controller = VaultController();
      await controller.openVault(dir.path);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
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

  Future<void> cleanUp(WidgetTester tester, {bool reload = true}) async {
    await tester.pumpWidget(const SizedBox());
    if (reload) await tester.runAsync(() => controller.reload());
    controller.dispose();
    AppSettings.overrideFile = null;
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        try {
          await dir.delete(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });
  }

  /// Lets real file work run until [done], however busy the computer is.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    final clock = Stopwatch()..start();
    while (!done() && clock.elapsed < const Duration(seconds: 20)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await tester.pumpAndSettle();
  }

  bool shows(Key key) => find.byKey(key).evaluate().isNotEmpty;

  /// Opens "+", types [text] and presses Save.
  Future<void> writeQuickNote(WidgetTester tester, String text) async {
    await tester.tap(find.byKey(const Key('mobile-fab')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-body')), text);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('quick-done'))),
    );
  }

  testWidgets(
    'home shows note cards; a note opens with a back arrow',
    (tester) async {
      await pumpPhone(tester);

      expect(find.byType(MobileHome), findsOneWidget);
      expect(find.byType(EditorPane), findsNothing);
      expect(find.byKey(const Key('note-card-Alpha')), findsOneWidget);
      expect(find.byKey(const Key('note-card-Gamma')), findsOneWidget);
      // The heading is the card title, not repeated in the preview.
      expect(find.text('body text'), findsOneWidget);

      await tester.tap(find.byKey(const Key('note-card-Beta')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mobile-note-screen')), findsOneWidget);
      expect(controller.current?.title, 'Beta');
      expect(find.widgetWithText(AppBar, 'Beta'), findsOneWidget);
      // One bar with one menu, and the pencil goes from reading to writing.
      expect(find.byIcon(TablerIcons.dotsVertical), findsOneWidget);
      await tester.tap(find.byKey(const Key('phone-mode')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Read (Ctrl+E)'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile-note-screen')), findsNothing);
      expect(find.byType(MobileHome), findsOneWidget);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets('search narrows the cards', (tester) async {
    await pumpPhone(tester);

    await tester.enterText(find.byKey(const Key('mobile-search')), 'other');
    await tester.pump();

    expect(find.byKey(const Key('note-card-Beta')), findsOneWidget);
    expect(find.byKey(const Key('note-card-Alpha')), findsNothing);

    await cleanUp(tester);
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets(
    '+ writes a quick note titled from its first line',
    (tester) async {
      await pumpPhone(tester);

      await writeQuickNote(tester, 'Buy cable\nfor the office');
      await waitFor(tester, () => !shows(const Key('quick-note-screen')));

      final file = File('${dir.path}/Buy cable.md');
      expect(file.existsSync(), isTrue);
      expect(
        file.readAsStringSync(),
        '# Buy cable\n\nBuy cable\nfor the office\n',
      );
      expect(find.byKey(const Key('note-card-Buy cable')), findsOneWidget);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a quick note that cannot be written keeps its text until it can',
    (tester) async {
      await pumpPhone(tester);
      // A folder in the file's place makes the write fail.
      final blocker = Directory('${dir.path}/Buy cable.md')..createSync();

      await writeQuickNote(tester, 'Buy cable\nfor the office');
      await waitFor(tester, () => shows(const Key('quick-save-failed')));
      expect(find.textContaining('Could not create the note'), findsOneWidget);

      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Buy cable\nfor the office'), findsOneWidget);

      // The system back gesture saves too, and must not lose the text either.
      await tester.runAsync(() => tester.binding.handlePopRoute());
      await waitFor(tester, () => shows(const Key('quick-save-failed')));
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      blocker.deleteSync();
      await tester.runAsync(
        () => tester.tap(find.byKey(const Key('quick-done'))),
      );
      await waitFor(tester, () => !shows(const Key('quick-note-screen')));
      expect(
        File('${dir.path}/Buy cable.md').readAsStringSync(),
        '# Buy cable\n\nBuy cable\nfor the office\n',
      );

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'a quick note that cannot be written can be discarded',
    (tester) async {
      await pumpPhone(tester);
      final before = controller.notes.length;
      Directory('${dir.path}/Buy cable.md').createSync();

      await writeQuickNote(tester, 'Buy cable');
      await waitFor(tester, () => shows(const Key('quick-save-failed')));
      await tester.tap(find.text('Discard note'));
      await waitFor(tester, () => !shows(const Key('quick-note-screen')));

      expect(controller.notes.length, before);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'an edit that cannot be saved is reported on the home screen',
    (tester) async {
      await pumpPhone(tester);
      final file = File('${dir.path}/Alpha.md');
      await tester.tap(find.byKey(const Key('note-card-Alpha')));
      await tester.pumpAndSettle();
      file.deleteSync();
      final blocker = Directory(file.path)..createSync();

      controller.editCurrentBody('# Alpha\nnew text');
      await tester.runAsync(controller.flushPendingSave);
      await tester.tap(find.byTooltip('Back'));
      await waitFor(tester, () => shows(const Key('mobile-save-error')));

      blocker.deleteSync();
      await tester.runAsync(() => tester.tap(find.text('Try again')));
      await waitFor(tester, () => !shows(const Key('mobile-save-error')));
      expect(file.readAsStringSync(), '# Alpha\nnew text');

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a note that cannot be archived stays, and the user is told',
    (tester) async {
      await pumpPhone(tester);
      // A file in the archive folder's place makes the move fail.
      File('${dir.path}/_archive').writeAsStringSync('');

      await tester.tap(find.byKey(const Key('note-card-Alpha')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-menu')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Archive')));
      await waitFor(
        tester,
        () =>
            find.textContaining('Could not archive').evaluate().isNotEmpty &&
            !shows(const Key('mobile-note-screen')),
      );

      expect(shows(const Key('note-card-Alpha')), isTrue);
      expect(File('${dir.path}/Alpha.md').existsSync(), isTrue);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'an empty quick note is discarded',
    (tester) async {
      await pumpPhone(tester);
      final before = controller.notes.length;

      await tester.tap(find.byKey(const Key('mobile-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(controller.notes.length, before);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a drawer project filters the cards',
    (tester) async {
      await pumpPhone(tester);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('drawer-hot')), findsOneWidget);
      expect(find.byKey(const Key('drawer-dashboard')), findsOneWidget);
      await tester.tap(find.byKey(const Key('drawer-project-Work')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('note-card-Gamma')), findsOneWidget);
      expect(find.byKey(const Key('note-card-Alpha')), findsNothing);

      // The chip clears the filter.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('mobile-filter-chip')),
          matching: find.byTooltip('Clear filter'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-card-Alpha')), findsOneWidget);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'long-press offers pin, and pinned cards come first',
    (tester) async {
      await pumpPhone(tester);

      await tester.longPress(find.byKey(const Key('note-card-Beta')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();

      expect(controller.isPinned('Beta'), isTrue);
      expect(find.text('PINNED'), findsOneWidget);
      expect(find.text('OTHERS'), findsOneWidget);

      // The pin's file is written on the test's fake clock, so a reload
      // here would wait for it forever.
      await cleanUp(tester, reload: false);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'the folders view shows notes inside their folders',
    (tester) async {
      await pumpPhone(tester);
      final work = find.byKey(const Key('mobile-folder-Work'));
      final gamma = find.byKey(const Key('note-card-Gamma'));
      expect(work, findsNothing);

      await tester.tap(find.byKey(const Key('mobile-folders-toggle')));
      await tester.pumpAndSettle();
      expect(work, findsOneWidget);
      expect(find.byKey(const Key('mobile-folder-')), findsOneWidget);
      expect(find.byType(NoteCard), findsNothing);

      await tester.tap(find.text('Work'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: work, matching: gamma), findsOneWidget);
      expect(find.byType(NoteCard), findsOneWidget);

      // A search opens the folders with a match and leaves out the others.
      await tester.enterText(find.byKey(const Key('mobile-search')), 'other');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-card-Beta')), findsOneWidget);
      expect(work, findsNothing);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile-folders-toggle')));
      await tester.pumpAndSettle();
      expect(work, findsNothing);
      expect(find.byType(NoteCard), findsNWidgets(3));

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'the folders view is remembered for the next start',
    (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.byKey(const Key('mobile-folders-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work'));
      final file = File('${dir.path}/phone_home.json');
      await waitFor(
        tester,
        () => file.existsSync() && file.readAsStringSync().contains('Work'),
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: controller),
            ChangeNotifierProvider(create: (_) => ExternalFilesController()),
          ],
          child: const MaterialApp(home: HomePage()),
        ),
      );
      await waitFor(tester, () => shows(const Key('mobile-folder-Work')));
      expect(find.byKey(const Key('note-card-Gamma')), findsOneWidget);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a quick note goes into the folder chosen for it',
    (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.byKey(const Key('mobile-fab')));
      await tester.pumpAndSettle();
      expect(find.text('Folder: Root folder'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('quick-body')), 'Buy cable');

      await tester.tap(find.byKey(const Key('quick-folder')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick-folder-Work')));
      await tester.pumpAndSettle();
      expect(find.text('Folder: Work'), findsOneWidget);
      expect(find.text('Buy cable'), findsOneWidget);

      await tester.runAsync(
        () => tester.tap(find.byKey(const Key('quick-done'))),
      );
      await waitFor(tester, () => !shows(const Key('quick-note-screen')));
      expect(File('${dir.path}/Work/Buy cable.md').existsSync(), isTrue);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a note is moved to a new folder from its card',
    (tester) async {
      await pumpPhone(tester);
      await tester.longPress(find.byKey(const Key('note-card-Alpha')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to folder…'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick-folder-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-folder-name')), 'Home');
      await tester.tap(find.text('Create'));

      final moved = File('${dir.path}/Home/Alpha.md');
      await waitFor(tester, moved.existsSync);
      await waitFor(
        tester,
        () => find.text('Moved to "Home"').evaluate().isNotEmpty,
      );
      expect(File('${dir.path}/Alpha.md').existsSync(), isFalse);

      await cleanUp(tester);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
