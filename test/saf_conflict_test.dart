import 'dart:io';

import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone's vault is a folder another device also writes to. The native
/// side is stood in for by [files], as in saf_backend_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('bloknot/saf');
  // The app's own folder on the phone, for the vault's settings.
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const tree = 'content://com.example.documents/tree/vault';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory tmp;
  late Map<String, String> files;
  late bool readsFail;
  late bool deletesFail;
  late VaultController c;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_saf_conflict');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    files = {'A.md': '# A', 'Work/B.md': '# B'};
    readsFail = false;
    deletesFail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = (call.arguments as Map?)?.cast<String, Object?>() ?? {};
      final path = args['path'] as String? ?? '';
      Map<String, Object?> entry(String rel) => {
        'relPath': rel,
        'modified': 1000,
      };
      switch (call.method) {
        case 'hasPermission':
          return true;
        case 'listMarkdown':
          return [
            for (final f in files.keys)
              if (f.endsWith('.md') && !f.startsWith('_')) entry(f),
          ];
        case 'listFolder':
          final prefix = path.isEmpty ? '' : '$path/';
          return [
            for (final f in files.keys)
              if (f.startsWith(prefix) &&
                  f.endsWith('.md') &&
                  !f.substring(prefix.length).contains('/'))
                entry(f.substring(prefix.length)),
          ];
        case 'listDirs':
          return ['Work'];
        case 'readFile':
          if (readsFail) throw PlatformException(code: 'saf_error');
          return files[path] ?? '';
        case 'lastModified':
          return DateTime(2026, 12, 25).millisecondsSinceEpoch;
        case 'writeFile':
          files[path] = args['content']! as String;
        case 'delete':
          if (deletesFail) throw PlatformException(code: 'saf_error');
          files.remove(path);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(paths, (_) async => tmp.path);
    c = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await c.openVault(tree);
    expect(c.openError, isNull);
  });

  tearDown(() async {
    readsFail = false;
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
        // Windows may still hold a handle.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<void> open(String title) async {
    c.select(c.notes.firstWhere((n) => n.title == title));
    await pumpEventQueue();
  }

  Iterable<String> copies() =>
      files.keys.where((path) => path.contains('(conflict'));

  test('an edit from the PC is kept as a copy in the same folder', () async {
    await open('B');
    files['Work/B.md'] = 'from the PC';
    c.editCurrentBody('from the phone');
    await c.flushPendingSave();

    expect(files['Work/B.md'], 'from the phone');
    expect(copies().single, startsWith('Work/B (conflict'));
    expect(files[copies().single], 'from the PC');
    expect(c.conflictNotice, isNotNull);
  });

  test('the phone\'s own saves are not a conflict', () async {
    await open('A');
    for (final text in ['one', 'one two']) {
      c.editCurrentBody(text);
      await c.flushPendingSave();
    }
    expect(files['A.md'], 'one two');
    expect(copies(), isEmpty);
  });

  test('opening a note shows what the PC wrote', () async {
    files['A.md'] = 'newer';
    await open('A');
    expect(c.current?.body, 'newer');
    expect(c.current?.modified, DateTime(2026, 12, 25));

    c.editCurrentBody('newer still');
    await c.flushPendingSave();
    expect(copies(), isEmpty);
  });

  test('a file that is gone is written again without a copy', () async {
    await open('A');
    files.remove('A.md');
    c.editCurrentBody('kept');
    await c.flushPendingSave();
    expect(files['A.md'], 'kept');
    expect(copies(), isEmpty);
  });

  test('nothing is overwritten while the file cannot be checked', () async {
    await open('A');
    files['A.md'] = 'from the PC';
    readsFail = true;
    c.editCurrentBody('from the phone');
    await c.flushPendingSave();
    expect(files['A.md'], 'from the PC');
    expect(c.isDirty, isTrue);
    expect(c.saveError, isNotNull);

    readsFail = false;
    await c.flushPendingSave();
    expect(files['A.md'], 'from the phone');
    expect(files[copies().single], 'from the PC');
  });

  test('a note moves to another folder and back', () async {
    await open('A');
    c.editCurrentBody('last words');
    await c.moveNote(c.current!, 'Work');

    expect(files.keys.where((f) => f.endsWith('.md')), {
      'Work/A.md',
      'Work/B.md',
    });
    expect(files['Work/A.md'], 'last words');
    expect(c.projectOf(c.current!), 'Work');

    await c.moveNote(c.current!, '');
    expect(files['A.md'], 'last words');
    expect(files.containsKey('Work/A.md'), isFalse);
  });

  test('a move that could not remove the old file is finished later', () async {
    await open('A');
    deletesFail = true;
    await expectLater(
      c.moveNote(c.current!, 'Work'),
      throwsA(isA<PlatformException>()),
    );
    // Nothing is lost, and the app still holds the note where it was.
    expect(files['A.md'], '# A');
    expect(c.projectOf(c.current!), '');

    deletesFail = false;
    await c.reload();
    await c.moveNote(c.notes.firstWhere((n) => c.projectOf(n) == ''), 'Work');
    expect(files.keys.where((f) => f.endsWith('.md')), {
      'Work/A.md',
      'Work/B.md',
    });
    expect(c.notes.where((n) => n.title == 'A'), hasLength(1));
  });
}
