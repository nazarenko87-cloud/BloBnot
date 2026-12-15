import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/ui/graph_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory tmp;
  late VaultController controller;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_graph');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    File('${tmp.path}/Prices.md').writeAsStringSync('# Prices\n\n[[Modules]]');
    File('${tmp.path}/Modules.md').writeAsStringSync('# Modules\n\n[[Prices]]');
    File('${tmp.path}/Staff.md').writeAsStringSync('# Staff');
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

  testWidgets('searching the graph counts hits; Enter opens the first', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(
          home: Scaffold(body: SizedBox(width: 600, child: GraphView())),
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byKey(const Key('graph-search')), 'mod');
    await tester.pump();
    expect(find.text('1 found'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(controller.current?.title, 'Modules');

    // Esc clears the search.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('1 found'), findsNothing);

    // Stop the layout ticker before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a graph of many notes settles and stays inside its view', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 60; i++) {
        File('${tmp.path}/N$i.md').writeAsStringSync(
          '# N$i\n[[N${(i * 7 + 3) % 60}]] [[N${(i + 1) % 60}]]',
        );
      }
      await controller.reload();
    });
    tester.view.physicalSize = const Size(420, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(home: Scaffold(body: GraphView())),
      ),
    );
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
