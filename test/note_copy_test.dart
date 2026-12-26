import 'dart:async';
import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone shows its own copy of the notes at once and compares it with the
/// cloud folder afterwards. The folder is stood in for by [files]; whatever
/// the copy says, it must never cost anyone their text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('bloknot/saf');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const tree = 'content://com.example.documents/tree/vault';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tmp;
  late Map<String, ({String text, int time})> files;
  late List<String> read;
  late List<String> changed;
  late bool writesFail;
  late bool offline;

  /// While set, listings wait for it: the cloud has not answered yet.
  Completer<void>? cloud;
  late VaultController c;

  void put(String path, String text, [int time = 1000]) =>
      files[path] = (text: text, time: time);
  File copyFile() => File('${tmp.path}/notes.json');
  List<String> titles() => [for (final n in c.notes) n.title];
  String bodyOf(String title) =>
      c.notes.firstWhere((n) => n.title == title).body;

  Future<Object?> native(MethodCall call) async {
    final args = (call.arguments as Map?)?.cast<String, Object?>() ?? {};
    final path = args['path'] as String? ?? '';
    List<Map<String, Object?>> list(bool Function(String) test, int cut) => [
      for (final MapEntry(:key, :value) in files.entries)
        if (key.endsWith('.md') && test(key))
          {'relPath': key.substring(cut), 'modified': value.time},
    ];
    switch (call.method) {
      case 'hasPermission':
        return true;
      case 'listDirs':
        return ['Work'];
      case 'listMarkdown':
        // A slow answer tells how things were when it was asked for.
        final seen = list((f) => !f.startsWith('_'), 0);
        await cloud?.future;
        if (offline) throw PlatformException(code: 'saf_error');
        return seen;
      case 'listFolder':
        final prefix = path.isEmpty ? '' : '$path/';
        return list(
          (f) =>
              f.startsWith(prefix) && !f.substring(prefix.length).contains('/'),
          prefix.length,
        );
      case 'readFile':
        if (offline) throw PlatformException(code: 'saf_error');
        read.add(path);
        return files[path]?.text ?? '';
      case 'lastModified':
        return files[path]?.time ?? 0;
      case 'writeFile':
        if (writesFail) throw PlatformException(code: 'saf_error');
        changed.add(path);
        put(path, args['content']! as String, 5000);
      case 'delete':
        changed.add(path);
        files.remove(path);
    }
    return null;
  }

  Future<void> settle() async {
    while (c.refreshing) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await c.saveCopy();
  }

  Future<void> start() async {
    c = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await c.openVault(tree);
    expect(c.openError, isNull);
  }

  /// The app is closed and started again, the cloud not answering yet.
  Future<void> restart() async {
    c.dispose();
    read.clear();
    changed.clear();
    cloud = Completer<void>();
    await start();
  }

  Future<void> answer() async {
    cloud!.complete();
    cloud = null;
    await settle();
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_copy');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    files = {};
    read = [];
    changed = [];
    writesFail = false;
    offline = false;
    cloud = null;
    put('A.md', '# A');
    put('Work/B.md', '# B');
    messenger
      ..setMockMethodCallHandler(channel, native)
      ..setMockMethodCallHandler(paths, (_) async => tmp.path);
    await start();
    await settle();
  });

  tearDown(() async {
    writesFail = false;
    offline = false;
    if (cloud != null) await answer();
    await c.flushPendingSave();
    c.dispose();
    messenger
      ..setMockMethodCallHandler(channel, null)
      ..setMockMethodCallHandler(paths, null);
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

  test('notes show before the cloud answers, then only news is read', () async {
    put('A.md', 'from the PC', 2000);
    put('New.md', 'new');
    files.remove('Work/B.md');
    await restart();

    expect(titles(), ['A', 'B']);
    expect(c.projects, ['Work']);
    expect(bodyOf('A'), '# A');
    expect(c.refreshing, isTrue);

    await answer();
    expect(titles(), ['A', 'New']);
    expect(bodyOf('A'), 'from the PC');
    expect(changed, isEmpty, reason: 'opening must not write to the vault');
  });

  test('unchanged notes are not read again', () async {
    await restart();
    await answer();
    expect(read.where((f) => !f.startsWith('_')), isEmpty);
    expect(titles(), ['A', 'B']);
  });

  test('an edit made on an old copy keeps the PC\'s text too', () async {
    put('A.md', 'from the PC', 2000);
    await restart();
    c.select(c.notes.first);
    c.editCurrentBody('from the phone');
    await c.flushPendingSave();
    await answer();

    expect(files['A.md']!.text, 'from the phone');
    final kept = files.keys.singleWhere((f) => f.contains('(conflict'));
    expect(files[kept]!.text, 'from the PC');
    expect(bodyOf('A'), 'from the phone');
    expect(titles(), hasLength(3));
  });

  test('an edit typed during the check is not undone by it', () async {
    await restart();
    c.select(c.notes.first);
    await pumpEventQueue();
    c.editCurrentBody('typed meanwhile');
    await answer();
    expect(c.current!.body, 'typed meanwhile');
    await c.flushPendingSave();
    expect(files['A.md']!.text, 'typed meanwhile');
  });

  test('a slow check cannot undo what was saved since', () async {
    await restart();
    await pumpEventQueue(); // the slow one has its list by now
    c.select(c.notes.first);
    c.editCurrentBody('saved meanwhile');
    await c.flushPendingSave();
    final slow = cloud!;
    cloud = null;
    unawaited(c.reload()); // this one is answered at once
    await Future<void>.delayed(const Duration(milliseconds: 100));
    slow.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await settle();
    expect(bodyOf('A'), 'saved meanwhile');
    expect(files['A.md']!.text, 'saved meanwhile');
  });

  test('an edit that never reached the file is not copied as saved', () async {
    c.select(c.notes.first);
    await pumpEventQueue();
    writesFail = true;
    c.editCurrentBody('never saved');
    await c.flushPendingSave();
    await c.saveCopy();

    expect(copyFile().readAsStringSync(), isNot(contains('never saved')));
    expect(copyFile().readAsStringSync(), contains('# A'));
  });

  test('a saved edit is in the copy for the next start', () async {
    c.select(c.notes.first);
    c.editCurrentBody('saved');
    await c.flushPendingSave();
    await c.saveCopy();
    await restart();
    expect(bodyOf('A'), 'saved');
  });

  test('secret notes are left out and come with the files', () async {
    await c.toggleSecret('A');
    expect(copyFile().readAsStringSync(), isNot(contains('# A')));

    await restart();
    expect(titles(), ['B']);
    await answer();
    expect(titles(), ['A', 'B']);
    expect(copyFile().readAsStringSync(), isNot(contains('# A')));
  });

  test('a note the cloud gave as empty is not remembered empty', () async {
    put('A.md', '', 2000);
    await c.reload();
    await settle();
    put('A.md', 'here it is', 2000);
    await restart();
    await answer();
    expect(bodyOf('A'), 'here it is');
  });

  test('without the cloud the copy stays, and the user is told', () async {
    await restart();
    offline = true;
    await answer();
    expect(titles(), ['A', 'B']);
    expect(c.openError, isNotNull);

    offline = false;
    await c.reload();
    expect(c.openError, isNull);
  });

  test('a damaged copy only makes the start slower', () async {
    copyFile().writeAsStringSync('{"version":1,"vault":"$tree","notes":[{');
    c.dispose();
    await start();
    expect(titles(), ['A', 'B']);
    expect(changed, isEmpty);
  });

  test('a rename waits until the names in the folder are known', () async {
    put('Taken.md', 'mine');
    await restart();
    final rename = c.renameNote(c.notes.first, 'Taken');
    await answer();
    expect((await rename)!.title, 'Taken (1)');
    expect(files['Taken.md']!.text, 'mine');
  });
}
