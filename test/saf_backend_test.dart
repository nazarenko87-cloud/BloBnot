import 'package:blobnot/models/note.dart';
import 'package:blobnot/services/saf_vault_storage.dart';
import 'package:blobnot/services/vault_backend.dart';
import 'package:blobnot/utils/hot_tasks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Android backend talks to the native side over the `bloknot/saf`
/// channel. These tests stand in for that native side, so the Dart half of
/// the Android path is covered on the desktop test runner.
///
/// Writes answer `null`: the native bridge must never hand the channel codec
/// a Kotlin `Unit` or a DocumentFile — doing so crashed the app on every save.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('bloknot/saf');
  const tree = 'content://com.example.documents/tree/vault';
  late List<MethodCall> calls;
  late Map<String, String> files;

  setUp(() {
    calls = [];
    files = {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final args = (call.arguments as Map?)?.cast<String, Object?>() ?? {};
          final path = args['path'] as String?;
          switch (call.method) {
            case 'readFile':
              return files[path] ?? '';
            case 'writeFile':
              files[path!] = args['content'] as String;
              return null;
            case 'hasPermission':
              return true;
            case 'listMarkdown' || 'listFolder':
              return [
                for (final f in files.keys)
                  if (f.endsWith('.md') && !f.startsWith('_'))
                    {'relPath': f, 'modified': 1000, 'uri': 'doc:$f'},
              ];
            case 'listDirs':
              return <Object?>[];
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('a content:// id selects the SAF backend', () {
    expect(isSafId(tree), isTrue);
    expect(openBackend(tree), isA<SafVaultStorage>());
    expect(openBackend(r'C:\vault'), isNot(isA<SafVaultStorage>()));
  });

  test('hot tasks round-trip through the channel', () async {
    final storage = SafVaultStorage(tree);
    final task = HotTask(
      id: 0,
      text: 'Call Oleg',
      created: DateTime(2026, 9, 22, 9, 15),
    );
    await storage.writeText(kHotTasksPath, serializeHotTasks([task]));

    final write = calls.firstWhere((c) => c.method == 'writeFile');
    expect(write.arguments['tree'], tree);
    expect(write.arguments['path'], '_hot/tasks.md');

    final back = parseHotTasks(
      await storage.readText(kHotTasksPath),
      now: DateTime(2026, 9, 22, 10),
    );
    expect(back.single.text, 'Call Oleg');
    expect(back.single.created, task.created);
  });

  test('a missing file reads as empty rather than throwing', () async {
    final storage = SafVaultStorage(tree);
    expect(await storage.readText(kHotArchivePath), '');
  });

  Note alpha() => Note(
    path: encodeSafPath(tree, 'Alpha.md'),
    title: 'Alpha',
    body: 'typed text',
    modified: DateTime(2026, 12, 26),
  );

  test('a note whose archive copy fails is not deleted', () async {
    files['Alpha.md'] = 'typed text';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final deleted = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'writeFile':
          throw PlatformException(code: 'saf_error', message: 'Cannot write');
        case 'delete':
          deleted.add(call.arguments);
          return null;
        case 'readFile':
          return files[(call.arguments as Map)['path']] ?? '';
        default:
          return <Object?>[];
      }
    });

    await expectLater(
      SafVaultStorage(tree).shelve(alpha(), kArchiveFolder),
      throwsA(isA<PlatformException>()),
    );
    expect(deleted, isEmpty);
  });

  test(
    'a note the provider reads as empty is archived with its text',
    () async {
      await SafVaultStorage(tree).shelve(alpha(), kArchiveFolder);
      expect(files['_archive/Alpha.md'], 'typed text');
    },
  );

  test('a failing native call surfaces as an exception', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'saf_error', message: 'no permission');
        });
    final storage = SafVaultStorage(tree);
    await expectLater(
      storage.writeText(kHotTasksPath, 'x'),
      throwsA(isA<PlatformException>()),
    );
  });

  test('notes are opened by the address their listing gave', () async {
    files['Work/A.md'] = '# A';

    final notes = await SafVaultStorage(tree).loadNotes();

    expect(notes.single.body, '# A');
    final read = calls.singleWhere((c) => c.method == 'readFile');
    expect((read.arguments as Map)['uri'], 'doc:Work/A.md');
  });
}
