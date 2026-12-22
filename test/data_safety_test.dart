import 'dart:convert';
import 'dart:io';

import 'package:blobnot/services/attachment_store.dart';
import 'package:blobnot/services/password_store.dart';
import 'package:blobnot/services/safe_file.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:blobnot/services/shared_map.dart';
import 'package:blobnot/state/external_files_controller.dart';
import 'package:blobnot/state/vault_controller.dart';
import 'package:blobnot/utils/line_reminders.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nothing typed here, or on a second PC with the same vault, may get lost.
void main() {
  late Directory tmp;
  late VaultController c;

  File f(String n) => File('${tmp.path}/$n');

  Future<VaultController> open() async {
    final v = VaultController(
      passwordStore: PasswordStore(file: File('${tmp.path}/pw.json')),
    );
    await v.openVault(tmp.path);
    return v;
  }

  void editElsewhere(String name, String body) {
    f(name)
      ..writeAsStringSync(body)
      ..setLastModifiedSync(DateTime.now().add(const Duration(minutes: 5)));
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('blobnot_safety');
    AppSettings.overrideFile = File('${tmp.path}/app.json');
    f('A.md').writeAsStringSync('# A');
    f('B.md').writeAsStringSync('# B\n[[A]]');
    Directory('${tmp.path}/Work').createSync();
    f('Work/W.md').writeAsStringSync('# W');
    c = await open();
  });

  tearDown(() async {
    await c.flushPendingSave();
    c.dispose();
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

  void select(String title) =>
      c.select(c.notes.firstWhere((n) => n.title == title));

  test('overlapping saves always end with the newest text', () async {
    select('A');
    for (var i = 0; i < 60; i++) {
      c.editCurrentBody('one $i ${'x' * 100000}');
      final a = c.flushPendingSave();
      await Future<void>.delayed(Duration(microseconds: 300 * (i % 20)));
      c.editCurrentBody('two $i');
      await Future.wait([a, c.flushPendingSave()]);
      expect(f('A.md').readAsStringSync(), 'two $i');
      expect(c.conflictNotice, isNull);
      expect(c.saveError, isNull);
    }
  });

  test('a flush also waits for a write that is already running', () async {
    select('A');
    c.editCurrentBody('last words ${'y' * 3000000}');
    final first = c.flushPendingSave();
    await Future<void>.delayed(Duration.zero);
    expect(c.isDirty, isTrue);
    await c.flushPendingSave();
    expect(f('A.md').readAsStringSync(), startsWith('last words'));
    expect(c.isDirty, isFalse);
    await first;
  });

  test('a new note never replaces a file synced from another PC', () async {
    f('Plan.md').writeAsStringSync('written at home');
    final note = await c.createNote('Plan');
    expect(f('Plan.md').readAsStringSync(), 'written at home');
    expect(note.title, 'Plan (1)');
    expect(note.body, startsWith('# Plan (1)'));
    expect(c.createdPath, note.path);
  });

  test('a field edit keeps what another PC wrote', () async {
    editElsewhere('A.md', 'changed at home');
    final a = c.notes.firstWhere((n) => n.title == 'A');
    await c.setNoteProperty(a.path, 'status', 'ok');
    final text = f('A.md').readAsStringSync();
    expect(text, contains('changed at home'));
    expect(text, contains('status: ok'));
  });

  test(
    'renaming a note keeps outside changes in the notes linking to it',
    () async {
      editElsewhere('B.md', '# B\n[[A]]\nadded at home');
      await c.renameNote(c.notes.firstWhere((n) => n.title == 'A'), 'Alpha');
      expect(f('B.md').readAsStringSync(), '# B\n[[Alpha]]\nadded at home');
    },
  );

  test('a deleted note stays deleted and can be taken back', () async {
    select('W');
    c.editCurrentBody('typed just now');
    await c.deleteNote(c.current!);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    expect(f('Work/W.md').existsSync(), isFalse);
    expect(c.notes.any((n) => n.title == 'W'), isFalse);

    final trash = await c.loadTrash();
    expect(trash.single.body, 'typed just now');
    await c.restoreTrashed(trash.single);
    expect(f('Work/W.md').readAsStringSync(), 'typed just now');
    expect(await c.loadTrash(), isEmpty);
  });

  test('a deleted project comes back note by note into its folder', () async {
    await c.deleteProject('Work');
    expect(c.projects, isEmpty);
    await c.restoreArchived((await c.loadArchived()).single);
    expect(f('Work/W.md').existsSync(), isTrue);
    expect(c.projects, ['Work']);
  });

  test('pins, reminders and settings of two PCs are merged', () async {
    final home = await open();
    await home.togglePin('A');
    await home.setReminder('A', DateTime(2040));
    await home.setTheme(style: 'sage');
    await c.togglePin('B');
    await c.setReminder('B', DateTime(2041));
    await c.setTheme(editorScale: 1.2);
    await home.togglePin('A'); // and taken off again

    final fresh = await open();
    expect(fresh.isPinned('A'), isFalse);
    expect(fresh.isPinned('B'), isTrue);
    expect(fresh.reminders.keys, unorderedEquals(['A', 'B']));
    expect(fresh.settings.themeStyle, 'sage');
    expect(fresh.settings.editorScale, 1.2);

    await c.reload();
    expect(c.reminders.keys, unorderedEquals(['A', 'B']));
    home.dispose();
    fresh.dispose();
  });

  test('a damaged small file does not wipe what the app holds', () async {
    await c.togglePin('A');
    f('pinned.json').writeAsStringSync('["A"');
    await c.reload();
    expect(c.isPinned('A'), isTrue);
    await c.togglePin('B');
    expect(jsonDecode(f('pinned.json').readAsStringSync()), ['A', 'B']);
  });

  test('a refresh reads only the files that changed', () async {
    final a = c.notes.firstWhere((n) => n.title == 'A');
    editElsewhere('B.md', 'new B');
    await c.reload();
    expect(identical(c.notes.firstWhere((n) => n.title == 'A'), a), isTrue);
    expect(c.notes.firstWhere((n) => n.title == 'B').body, 'new B');
  });

  test('text typed over an outside change is saved with a copy kept', () async {
    select('A');
    c.editCurrentBody('mine');
    editElsewhere('A.md', 'theirs');
    await c.reload();
    c.editCurrentBody('mine, more');
    await c.flushPendingSave();
    expect(f('A.md').readAsStringSync(), 'mine, more');
    final copies = tmp.listSync().whereType<File>().where(
      (x) => x.path.contains('(conflict '),
    );
    expect(copies.single.readAsStringSync(), 'theirs');
  });

  test('a due reminder can be put off', () async {
    await c.addEvent('Call', DateTime(2040));
    final past = DateTime.now().subtract(const Duration(hours: 1));
    final later = DateTime(2042, 1, 2, 9);
    final moved = LineReminders.moveDue(
      'x ${LineReminders.buildTag(past)}',
      DateTime.now(),
      later,
    );
    expect(LineReminders.parseAll(moved!).single, later);
  });

  group('attachment links', () {
    test('names with brackets, spaces and a bare percent', () {
      for (final name in ['photo (1).png', 'a & b.pdf', 'смета.xlsx']) {
        final link = '[x](attachments/${AttachmentStore.encodeName(name)})';
        expect(AttachmentStore.referencedIn('text $link'), [name]);
        expect(AttachmentStore.stripLink('text $link', name), 'text ');
      }
      // As earlier versions wrote it.
      final old = Uri.encodeComponent('photo (1).png');
      expect(AttachmentStore.referencedIn('![x](attachments/$old)'), [
        'photo (1).png',
      ]);
      expect(AttachmentStore.referencedIn('![x](attachments/100%.png)'), [
        '100%.png',
      ]);
    });

    test('a name leading out of the folder is not opened', () async {
      final store = AttachmentStore(tmp.path);
      expect(await store.open('../A.md'), isFalse);
      expect(await store.open('missing.pdf'), isFalse);
    });
  });

  test('mergeChanges takes both sides and prefers its own on a clash', () {
    expect(
      mergeChanges(
        base: {'a': 1, 'b': 1, 'c': 1},
        mine: {'a': 2, 'c': 1, 'x': 9},
        theirs: {'a': 3, 'b': 1, 'y': 8},
      ),
      {'a': 2, 'x': 9, 'y': 8},
    );
  });

  group('files from outside', () {
    test('old Windows and UTF-16 texts are readable', () async {
      // "Привет, їжак" in Windows-1251.
      const cp1251 = [
        0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2, 0x2c, 0x20, //
        0xbf, 0xe6, 0xe0, 0xea,
      ];
      expect(decodeForeignText(cp1251), 'Привет, їжак');
      expect(decodeForeignText([0xff, 0xfe, 0x1f, 0x04]), 'П');
      expect(decodeForeignText(utf8.encode('Привет')), 'Привет');
    });

    test('closing a tab keeps the shown one shown', () async {
      final files = ExternalFilesController();
      for (final n in ['1.txt', '2.txt', '3.txt']) {
        f(n).writeAsStringSync(n);
        await files.open(f(n).path);
      }
      files.select(1);
      files.close(0);
      expect(files.active!.title, '2.txt');
      files.deactivate();
      expect(files.active, isNull);
      expect(files.files, hasLength(2));
    });
  });
}
