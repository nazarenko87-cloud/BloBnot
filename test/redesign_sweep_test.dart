import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/home_page.dart';
import 'package:blobnot/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Every redesigned style, in light and dark, in every layout and at the
/// sizes a window or a phone takes: nothing may overflow or throw.
void main() {
  late Directory tmp;
  late VaultController controller;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_sweep');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    Directory(
      '${tmp.path}/Очень длинное название папки для проверки обрезки',
    ).createSync();
    final long = StringBuffer('# Long\n\n');
    for (var i = 0; i < 200; i++) {
      long.writeln(
        '- [${i.isEven ? 'x' : ' '}] Line $i with **bold** and a '
        '[[Other]] link and `code`, long enough to wrap onto a second row '
        'in a narrow window #tag${i % 5}',
      );
    }
    File(
      '${tmp.path}/Очень длинное название папки для проверки обрезки/'
      'Очень длинное название заметки для проверки обрезки.md',
    ).writeAsStringSync(long.toString());
    File('${tmp.path}/Other.md').writeAsStringSync(
      '---\nstatus: draft\n---\n# Other\n\n'
      '| A | B | C |\n|---|---|---|\n| 1 | 2 | 3 |\n\n'
      '> [!WARNING]\n> Careful\n\n```\ncode\n```\n',
    );
    File('${tmp.path}/Empty.md').writeAsStringSync('');
    File('${tmp.path}/Secret.md').writeAsStringSync('# Secret\n\npassword');
    controller = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await controller.openVault(tmp.path);
    await controller.toggleSecret('Secret');
  });

  tearDownAll(() async {
    controller.dispose();
    AppSettings.overrideFile = null;
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // ignore
    }
  });

  const sizes = [
    Size(1920, 1080),
    Size(1400, 900),
    Size(1000, 700),
    Size(820, 640),
    Size(420, 800),
  ];
  final styles = kThemeStyles.where((s) => s.lightPane != null).toList();

  for (final layout in ['columns', 'horizontal', 'classic']) {
    for (final style in styles) {
      testWidgets('$layout / ${style.id}: no overflow in any size or mode', (
        tester,
      ) async {
        final problems = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) =>
            problems.add(d.exceptionAsString().split('\n').first);
        addTearDown(() => FlutterError.onError = old);
        addTearDown(tester.view.reset);
        tester.view.devicePixelRatio = 1;

        for (final dark in [false, true]) {
          await tester.runAsync(
            () => controller.setTheme(
              layout: layout,
              style: style.id,
              mode: dark ? 'dark' : 'light',
            ),
          );
          for (final size in sizes) {
            tester.view.physicalSize = size;
            await tester.pumpWidget(
              MultiProvider(
                providers: [
                  ChangeNotifierProvider.value(value: controller),
                  ChangeNotifierProvider(
                    create: (_) => ExternalFilesController(),
                  ),
                ],
                child: Consumer<VaultController>(
                  builder: (context, c, _) => MaterialApp(
                    theme: buildTheme(
                      styleId: c.settings.themeStyle,
                      accentIndex: 0,
                      dark: false,
                    ),
                    darkTheme: buildTheme(
                      styleId: c.settings.themeStyle,
                      accentIndex: 0,
                      dark: true,
                    ),
                    themeMode: themeModeOf(c.settings.themeMode),
                    home: const HomePage(),
                  ),
                ),
              ),
            );
            for (final title in ['Long', 'Other', 'Empty', 'Secret']) {
              controller.select(
                controller.notes.firstWhere(
                  (n) =>
                      n.title.startsWith(title) ||
                      n.title.startsWith('Очень длинное название заметки') &&
                          title == 'Long',
                ),
              );
              await tester.pump();
            }
            // The tree and the list with everything open.
            await tester.pump(const Duration(milliseconds: 50));
            if (problems.isNotEmpty) {
              fail('${style.id} dark=$dark $size: ${problems.first}');
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
