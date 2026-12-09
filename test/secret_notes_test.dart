import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory tmp;
  late VaultController controller;

  Future<VaultController> open() async {
    final c = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await c.openVault(tmp.path);
    return c;
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_secret');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    File(
      '${tmp.path}/Logins.md',
    ).writeAsStringSync('# Logins\n\nmail: someone@example.com pass: hunter2');
    File('${tmp.path}/Plan.md').writeAsStringSync('# Plan\n\nCall supplier');
    controller = await open();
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

  test(
    'the secret mark is saved, follows a rename, leaves with the note',
    () async {
      await controller.toggleSecret('Logins');
      expect(File('${tmp.path}/secret.json').readAsStringSync(), '["Logins"]');

      final reopened = await open();
      expect(reopened.isSecret('Logins'), isTrue);
      expect(reopened.isSecret('Plan'), isFalse);
      reopened.dispose();

      final note = controller.notes.firstWhere((n) => n.title == 'Logins');
      await controller.renameNote(note, 'Passwords');
      expect(controller.isSecret('Passwords'), isTrue);
      expect(controller.isSecret('Logins'), isFalse);

      final renamed = controller.notes.firstWhere(
        (n) => n.title == 'Passwords',
      );
      await controller.archiveNote(renamed);
      expect(controller.isSecret('Passwords'), isFalse);
    },
  );

  testWidgets('a secret note hides its text until Show, and again later', (
    tester,
  ) async {
    await tester.runAsync(() => controller.toggleSecret('Logins'));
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
    await tester.pump();

    // The list shows the mark, never the text.
    expect(find.text('🔒 Secret note'), findsOneWidget);
    expect(find.textContaining('hunter2', findRichText: true), findsNothing);

    controller.select(controller.notes.firstWhere((n) => n.title == 'Logins'));
    await tester.pump();
    expect(find.byKey(const Key('secret-cover')), findsOneWidget);
    expect(find.textContaining('hunter2', findRichText: true), findsNothing);

    await tester.tap(find.byKey(const Key('secret-show')));
    await tester.pump();
    expect(find.byKey(const Key('secret-cover')), findsNothing);
    expect(find.textContaining('hunter2', findRichText: true), findsWidgets);

    // Another note, then back: hidden again.
    controller.select(controller.notes.firstWhere((n) => n.title == 'Plan'));
    await tester.pump();
    controller.select(controller.notes.firstWhere((n) => n.title == 'Logins'));
    await tester.pump();
    expect(find.byKey(const Key('secret-cover')), findsOneWidget);
  });
}
