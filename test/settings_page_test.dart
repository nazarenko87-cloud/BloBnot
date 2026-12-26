import 'dart:io';

import 'package:blobnot/services/backup_service.dart';
import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/ui/settings_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  late Directory tmp;
  late VaultController controller;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_settings');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    File('${tmp.path}/Note.md').writeAsStringSync('# Note\nbody');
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

  Future<void> open(WidgetTester tester, Size size) async {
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
    final context = tester.element(find.byType(HomePage));
    showSettingsDialog(context);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final size in const [Size(1280, 800), Size(420, 800)]) {
    testWidgets('every section fits at ${size.width.round()} px', (
      tester,
    ) async {
      await open(tester, size);
      expect(find.byKey(const Key('settings-page')), findsOneWidget);
      for (final label in [
        'Appearance',
        'Editor',
        'Notes storage',
        'Security',
        'About',
      ]) {
        for (var i = 0; i < 6 && find.text(label).evaluate().isEmpty; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(-150, 0));
          await tester.pump();
        }
        await tester.tap(find.text(label).first);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull, reason: label);
      }
    });
  }

  testWidgets('the reading switch is saved and the Back button leaves', (
    tester,
  ) async {
    await open(tester, const Size(1280, 800));
    await tester.tap(find.text('Editor').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.settings.openForReading, isTrue);
    await tester.tap(find.byKey(const Key('setting-open-reading')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.settings.openForReading, isFalse);

    await tester.tap(find.byKey(const Key('settings-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('settings-page')), findsNothing);
  });

  test('openForReading survives a round trip and defaults to on', () {
    expect(const VaultSettings().openForReading, isTrue);
    final off = const VaultSettings().copyWith(openForReading: false);
    expect(VaultSettings.fromJson(off.toJson()).openForReading, isFalse);
    expect(VaultSettings.fromJson(const {}).openForReading, isTrue);
  });

  testWidgets('with the switch off a note opens in the editor', (tester) async {
    await tester.runAsync(() => controller.setTheme(openForReading: false));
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
    expect(
      find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text.startsWith('# Note'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a phone is not asked about the window layout', (tester) async {
    await open(tester, const Size(420, 800));
    expect(find.byKey(const Key('setting-layout')), findsNothing);
    expect(
      tester.widget(find.byKey(const Key('setting-mode'))),
      isA<DropdownButton<String>>(),
    );
  });

  testWidgets('a wide window offers its layouts', (tester) async {
    await open(tester, const Size(1280, 800));
    expect(find.byKey(const Key('setting-layout')), findsOneWidget);
  });

  testWidgets('a running backup shows its progress and cannot be doubled', (
    tester,
  ) async {
    addTearDown(() => BackupService.progress.value = null);
    await open(tester, const Size(1280, 800));
    await tester.tap(find.text('Notes storage').first);
    await tester.pump(const Duration(milliseconds: 500));
    ButtonStyleButton button() =>
        tester.widget(find.byKey(const Key('setting-backup')));
    expect(button().onPressed, isNotNull);

    BackupService.progress.value = 0.427;
    await tester.pump();
    expect(find.text('Backing up… 42%'), findsOneWidget);
    expect(button().onPressed, isNull);
  });

  testWidgets(
    'the window can be closed from Settings',
    (tester) async {
      await open(tester, const Size(1280, 800));
      // HomePage stands without its own bar here, so this one is Settings'.
      expect(find.byType(WindowCaption), findsOneWidget);
      expect(find.byType(WindowCaptionButton), findsNWidgets(3));
    },
    skip: !Platform.isWindows, // other systems draw the title bar themselves
  );
}
