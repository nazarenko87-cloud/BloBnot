import 'package:flutter/services.dart' show PlatformException;

import '../models/note.dart';
import 'saf_channel.dart';
import 'vault_backend.dart';

/// Android Storage Access Framework vault: notes are `.md` files inside a
/// user-picked, persisted tree URI (so the vault can live in a cloud-synced
/// folder like Google Drive). Note paths are encoded `treeUri<sep>relPath`
/// (see [encodeSafPath] / [safRelPath]); [relPath] segments use '/'.
class SafVaultStorage implements VaultBackend {
  SafVaultStorage(this.treeUri);

  /// The persisted `content://` tree URI.
  final String treeUri;

  @override
  String get id => treeUri;

  @override
  Future<bool> available() => SafChannel.hasPermission(treeUri);

  static const _templates = '_templates';

  String _basename(String rel) => rel.split('/').last;
  String _titleOf(String rel) {
    final name = _basename(rel);
    return name.toLowerCase().endsWith('.md')
        ? name.substring(0, name.length - 3)
        : name;
  }

  Note _note(String rel, String body, int modifiedMs) => Note(
    path: encodeSafPath(treeUri, rel),
    title: _titleOf(rel),
    body: body,
    modified: DateTime.fromMillisecondsSinceEpoch(modifiedMs),
  );

  /// Read many notes in bounded-parallel batches so a large vault does not
  /// fire hundreds of channel calls at once.
  ///
  /// A file that cannot be read is left out and named in [skipped]; it must
  /// not stop the whole vault from opening.
  Future<List<Note>> _readAll(
    List<Map<String, dynamic>> entries, {
    List<Note> known = const [],
  }) async {
    final byPath = {for (final n in known) n.path: n};
    final notes = <Note>[];
    final unreadable = <String>[];
    const batch = 16;
    for (var i = 0; i < entries.length; i += batch) {
      final chunk = entries.skip(i).take(batch);
      notes.addAll(
        (await Future.wait(
          chunk.map((e) async {
            final rel = e['relPath'] as String;
            final time = (e['modified'] as num?)?.toInt() ?? 0;
            final have = byPath[encodeSafPath(treeUri, rel)];
            if (have != null &&
                time > 0 &&
                have.modified.millisecondsSinceEpoch == time) {
              return have;
            }
            try {
              final body = await SafChannel.readFile(
                treeUri,
                rel,
                uri: e['uri'] as String?,
              );
              return _note(rel, body, time);
            } on PlatformException {
              unreadable.add(_titleOf(rel));
              return null;
            }
          }),
        )).nonNulls,
      );
    }
    skipped = unreadable..sort();
    return notes;
  }

  @override
  List<String> skipped = const [];

  @override
  Future<List<Note>> loadNotes({List<Note> known = const []}) async {
    final entries = await SafChannel.listMarkdown(treeUri);
    final notes = await _readAll(entries, known: known);
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  @override
  Future<Note> write(Note note) async {
    final rel = safRelPath(note.path);
    await SafChannel.writeFile(treeUri, rel, note.body);
    return note.copyWith(modified: DateTime.now());
  }

  /// SAF writes do not report the file's real modification time (see
  /// [write]), so the text itself is compared rather than the time.
  ///
  /// A file that is gone, or that a cloud provider has not fetched yet, reads
  /// as empty: that is never taken for someone's edit.
  @override
  Future<Note?> readIfChanged(Note note) async {
    final rel = safRelPath(note.path);
    final body = await SafChannel.readFile(treeUri, rel);
    if (body.isEmpty || body == note.body) return null;
    final time = await SafChannel.lastModified(treeUri, rel);
    return note.copyWith(
      body: body,
      modified: time > 0 ? DateTime.fromMillisecondsSinceEpoch(time) : null,
    );
  }

  @override
  Future<Note> create(String title, {String? subfolder, String? body}) async {
    final folder = subfolder ?? '';
    final name = await _uniqueName(folder, title);
    final rel = folder.isEmpty ? name : '$folder/$name';
    final text = body ?? '# ${_titleOf(rel)}\n\n';
    await SafChannel.writeFile(treeUri, rel, text);
    return _note(rel, text, DateTime.now().millisecondsSinceEpoch);
  }

  @override
  Future<Note> rename(Note note, String newTitle) async {
    final rel = safRelPath(note.path);
    final slash = rel.lastIndexOf('/');
    final dir = slash < 0 ? '' : rel.substring(0, slash + 1);
    final newRel = '$dir$newTitle.md';
    await SafChannel.rename(treeUri, rel, newRel);
    return note.copyWith(path: encodeSafPath(treeUri, newRel), title: newTitle);
  }

  @override
  Future<void> delete(Note note) =>
      SafChannel.delete(treeUri, safRelPath(note.path));

  @override
  Future<List<Note>> loadTemplates() async {
    final entries = await SafChannel.listFolder(treeUri, _templates);
    final notes = await _readAll(
      entries
          .map((e) => {...e, 'relPath': '$_templates/${e['relPath']}'})
          .toList(),
    );
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  @override
  Future<List<String>> listProjects() async {
    final dirs = await SafChannel.listDirs(treeUri);
    dirs.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return dirs;
  }

  @override
  Future<void> createProject(String name) => SafChannel.mkdir(treeUri, name);

  @override
  Future<void> renameProject(String name, String newName) =>
      SafChannel.rename(treeUri, name, newName);

  @override
  Future<List<String>> deleteProject(String name) async {
    final shelved = <String>[];
    // Archive the project's notes first (soft delete), then drop the folder.
    final all = await SafChannel.listMarkdown(treeUri);
    for (final e in all) {
      final rel = e['relPath'] as String;
      if (rel == '$name/${_basename(rel)}' || rel.startsWith('$name/')) {
        final body = await SafChannel.readFile(treeUri, rel);
        shelved.add(await shelve(_note(rel, body, 0), kArchiveFolder));
      }
    }
    await SafChannel.delete(treeUri, name);
    return shelved;
  }

  @override
  String projectOf(Note note) {
    final rel = safRelPath(note.path);
    final i = rel.indexOf('/');
    return i < 0 ? '' : rel.substring(0, i);
  }

  @override
  Future<String> shelve(Note note, String folder) => _moveTo(note, folder);

  /// Moves [note]'s file into [folder] ('' for the vault root) and returns
  /// its name there.
  Future<String> _moveTo(Note note, String folder) async {
    final rel = safRelPath(note.path);
    final onDisk = await SafChannel.readFile(treeUri, rel);
    // A file the provider no longer finds reads as empty: put away the text
    // the app still holds, not a blank note.
    final body = onDisk.isEmpty ? note.body : onDisk;
    // SAF cannot move, only copy and delete. If an earlier attempt copied
    // this note and then failed to delete it, the copy is already there:
    // do not make a second "(1)" one, just finish the delete.
    var dest = '${note.title}.md';
    if (!await _copyExists(folder, note.title, body)) {
      dest = await _uniqueName(folder, note.title);
      await SafChannel.writeFile(treeUri, _relIn(folder, dest), body);
    }
    await SafChannel.delete(treeUri, rel);
    return dest;
  }

  Future<bool> _copyExists(String folder, String title, String body) async {
    final wanted = '$title.md'.toLowerCase();
    final entries = await SafChannel.listFolder(treeUri, folder);
    for (final e in entries) {
      final name = e['relPath'] as String;
      if (name.toLowerCase() != wanted) continue;
      return await SafChannel.readFile(treeUri, _relIn(folder, name)) == body;
    }
    return false;
  }

  @override
  Future<List<Note>> loadShelf(String folder) async {
    final entries = await SafChannel.listFolder(treeUri, folder);
    final notes = await _readAll(
      entries.map((e) => {...e, 'relPath': '$folder/${e['relPath']}'}).toList(),
    );
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  @override
  Future<Note> move(Note note, String folder) async {
    final name = await _moveTo(note, folder);
    return note.copyWith(
      path: encodeSafPath(treeUri, _relIn(folder, name)),
      title: _titleOf(name),
    );
  }

  String _relIn(String folder, String name) =>
      folder.isEmpty ? name : '$folder/$name';

  /// A `<title>.md` name in [relDir] that doesn't collide, appending ` (n)`.
  Future<String> _uniqueName(String relDir, String title) async {
    final existing = (await SafChannel.listFolder(
      treeUri,
      relDir,
    )).map((e) => (e['relPath'] as String).toLowerCase()).toSet();
    var name = '$title.md';
    var i = 1;
    while (existing.contains(name.toLowerCase())) {
      name = '$title ($i).md';
      i++;
    }
    return name;
  }

  @override
  Future<String> readText(String relPath) =>
      SafChannel.readFile(treeUri, relPath);

  @override
  Future<void> writeText(String relPath, String content) =>
      SafChannel.writeFile(treeUri, relPath, content);
}
