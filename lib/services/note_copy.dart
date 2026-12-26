import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/note.dart';
import 'safe_file.dart';
import 'vault_backend.dart';

/// What the phone last saw in its vault, so the notes can be shown before
/// the cloud folder has answered. Only ever a picture: the vault's files are
/// the notes, and nothing is written to them from here.
///
/// Kept in the app's cache folder, which Android leaves out of its cloud
/// backups and may empty at any time; without the file the vault simply
/// opens the slow way.
class NoteCopy {
  const NoteCopy({required this.projects, required this.notes});

  final List<String> projects;
  final List<Note> notes;

  static const _version = 1;

  static Future<File> _file() async =>
      File(p.join((await getApplicationCacheDirectory()).path, 'notes.json'));

  /// The copy of vault [id]; null when there is none that can be used.
  static Future<NoteCopy?> load(String id) async {
    if (!isSafId(id)) return null;
    try {
      final path = (await _file()).path;
      return await Isolate.run(() => _decode(File(path), id));
    } catch (_) {
      return null; // missing, damaged or of another version
    }
  }

  static NoteCopy? _decode(File file, String id) {
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (raw['version'] != _version || raw['vault'] != id) return null;
    return NoteCopy(
      projects: (raw['projects'] as List).cast<String>(),
      notes: [
        for (final n in (raw['notes'] as List).cast<Map<String, dynamic>>())
          Note(
            path: n['path'] as String,
            title: n['title'] as String,
            body: n['body'] as String,
            modified: DateTime.fromMillisecondsSinceEpoch(n['modified'] as int),
          ),
      ],
    );
  }

  /// Remembers this copy as that of vault [id].
  Future<void> save(String id) async {
    if (!isSafId(id)) return;
    try {
      final data = {
        'version': _version,
        'vault': id,
        'projects': projects,
        'notes': [
          for (final n in notes)
            {
              'path': n.path,
              'title': n.title,
              'body': n.body,
              'modified': n.modified.millisecondsSinceEpoch,
            },
        ],
      };
      final text = await _encode(data);
      await writeFileAtomic(await _file(), text);
    } on Exception {
      // The next start is only slower, or shows an older picture.
    }
  }

  static Future<String> _encode(Map<String, Object> data) =>
      Isolate.run(() => jsonEncode(data));
}
