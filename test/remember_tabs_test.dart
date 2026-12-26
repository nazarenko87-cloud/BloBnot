import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/models/note.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_tabs_mem');
    AppSettings.overrideFile = File('${tmp.path}/app/settings.json');
    Directory('${tmp.path}/vault').createSync();
    for (final t in ['A', 'B', 'C']) {
      File('${tmp.path}/vault/$t.md').writeAsStringSync('# $t\n');
    }
  });

  tearDown(() async {
    AppSettings.overrideFile = null;
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle; the temp dir is cleaned up later.
    }
  });

  Future<VaultController> open() async {
    final c = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await c.openVault('${tmp.path}/vault');
    return c;
  }

  /// Saving is fire-and-forget: waits until the open tabs of [c] are on disk,
  /// however slow the machine is.
  Future<void> tabsSaved(VaultController c) async {
    final wanted = [for (final n in c.openTabs) n.path];
    for (var i = 0; i < 500; i++) {
      final all = await AppState.read('tabs');
      final saved = all is Map ? all['${tmp.path}/vault'] : null;
      if (saved is Map &&
          saved['current'] == c.current?.path &&
          listEquals(saved['open'] as List?, wanted)) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('the tabs were not saved');
  }

  test('the next start reopens the same tabs and note', () async {
    final first = await open();
    Note? byTitle(String t) => first.notes.firstWhere((n) => n.title == t);
    first.select(byTitle('B')!);
    first.select(byTitle('C')!);
    first.select(byTitle('B')!);
    await tabsSaved(first);
    first.dispose();

    final second = await open();
    expect(second.openTabs.map((n) => n.title), ['A', 'B', 'C']);
    expect(second.current?.title, 'B');
    second.dispose();
  });

  test('tabs for notes deleted since are dropped', () async {
    final first = await open();
    first.select(first.notes.firstWhere((n) => n.title == 'C'));
    await tabsSaved(first);
    first.dispose();
    File('${tmp.path}/vault/C.md').deleteSync();

    final second = await open();
    expect(second.openTabs.map((n) => n.title), ['A']);
    expect(second.current?.title, 'A');
    second.dispose();
  });
}
