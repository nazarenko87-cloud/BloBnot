import 'dart:io';
import 'package:path/path.dart' as p;
import '../l10n/tr.dart';
import '../models/note.dart';
import 'vault_backend.dart';
import 'safe_file.dart';

/// File-system backed vault: notes are plain `.md` files inside [root].
///
/// Desktop (dart:io). Sub-folders are treated as "projects"; the top level
/// plus each folder are scanned one level deep. See [SafVaultStorage] for the
/// Android (SAF) implementation of the same [VaultBackend] contract.
class VaultStorage implements VaultBackend {
  final String root;
  VaultStorage(this.root);

  @override
  String get id => root;

  Directory get _dir => Directory(root);

  bool get exists => _dir.existsSync();

  @override
  Future<bool> available() async => exists;

  /// All `.md` files in the vault, recursively, skipping dot-folders and
  /// the reserved `_archive` folder. Files are read in parallel batches so
  /// opening a cloud-synced vault does not stall on file-at-a-time I/O.
  @override
  Future<List<Note>> loadNotes({List<Note> known = const []}) async {
    if (!exists) return [];
    final files = <File>[];
    // Walk by hand so reserved folders are never entered: a recursive
    // listing would enumerate every attachment and archived note first and
    // only then throw them away — slow on a cloud-synced drive.
    Future<void> walk(Directory dir) async {
      final subdirs = <Directory>[];
      await for (final entity in dir.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (entity is File) {
          if (!name.startsWith('.') && name.toLowerCase().endsWith('.md')) {
            files.add(entity);
          }
        } else if (entity is Directory) {
          if (!name.startsWith('.') && !_reservedDirs.contains(name)) {
            subdirs.add(entity);
          }
        }
      }
      await Future.wait(subdirs.map(walk));
    }

    await walk(_dir);
    final byPath = {for (final n in known) n.path: n};
    final notes = <Note>[];
    final unreadable = <String>[];
    // One file that cannot be read (locked by the sync client, damaged) is
    // skipped and reported; it must not stop the whole vault from opening.
    Future<Note?> readOrSkip(File f) async {
      try {
        return await _readFile(f, known: byPath[f.path]);
      } on IOException {
        unreadable.add(Note.titleFromPath(f.path));
        return byPath[f.path]; // the copy read earlier, if there is one
      }
    }

    const batch = 24;
    for (var i = 0; i < files.length; i += batch) {
      final chunk = files.skip(i).take(batch);
      notes.addAll((await Future.wait(chunk.map(readOrSkip))).nonNulls);
    }
    skipped = unreadable..sort();
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  @override
  List<String> skipped = const [];

  Future<Note> _readFile(File f, {Note? known}) async {
    final stat = await f.stat();
    if (known != null &&
        stat.modified == known.modified &&
        stat.size == known.byteLength) {
      return known;
    }
    return Note(
      path: f.path,
      title: Note.titleFromPath(f.path),
      // Retries a briefly locked file and tolerates a stray invalid byte.
      body: await readTextFile(f) ?? '',
      modified: stat.modified,
    );
  }

  @override
  Future<Note> write(Note note) async {
    final f = File(note.path);
    await _replaceFile(f, note.body);
    final stat = await f.stat();
    return note.copyWith(modified: stat.modified);
  }

  @override
  Future<Note?> readIfChanged(Note note) async {
    final f = File(note.path);
    if (!await f.exists()) return null;
    final stat = await f.stat();
    // Any difference counts, not only "newer": a sync client may keep the
    // other device's (earlier) time on the file it brings down.
    if (stat.modified == note.modified) return null;
    final body = await readTextFile(f);
    if (body == null) return null;
    return note.copyWith(body: body, modified: stat.modified);
  }

  /// Writes [content] to a temp file beside [f] and renames it over [f], so
  /// a crash or a sync client reading mid-write sees the old file or the new
  /// one — never half of it.
  static Future<void> _replaceFile(File f, String content) async {
    await f.parent.create(recursive: true);
    final tmp = File(p.join(f.parent.path, '.${p.basename(f.path)}.tmp'));
    await tmp.writeAsString(content, flush: true);
    try {
      await tmp.rename(f.path);
      return;
    } on FileSystemException {
      // Some file systems will not rename over an existing file; fall back
      // to writing in place rather than failing the save.
    }
    try {
      await f.writeAsString(content, flush: true);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  @override
  Future<Note> create(String title, {String? subfolder, String? body}) async {
    final dir = subfolder == null ? root : p.join(root, subfolder);
    // The list in memory may not know a file another device has just synced:
    // ask the disk, and never write over what is there.
    var free = title;
    for (var i = 1; await File(p.join(dir, '$free.md')).exists(); i++) {
      free = '$title ($i)';
    }
    final note = Note(
      path: p.join(dir, '$free.md'),
      title: free,
      body: body ?? '# $free\n\n',
      modified: DateTime.now(),
    );
    return write(note);
  }

  @override
  Future<Note> rename(Note note, String newTitle) async {
    final newPath = p.join(p.dirname(note.path), '$newTitle.md');
    // A plain rename would silently replace a same-named note on POSIX.
    // Case-only renames are fine: on Windows it is the same file.
    if (newPath.toLowerCase() != note.path.toLowerCase() &&
        File(newPath).existsSync()) {
      throw FileSystemException(tr('A note with this name exists'), newPath);
    }
    await File(note.path).rename(newPath);
    return note.copyWith(path: newPath, title: newTitle);
  }

  @override
  Future<void> delete(Note note) async {
    final f = File(note.path);
    if (await f.exists()) await f.delete();
  }

  static const _reservedDirs = {
    '_archive',
    '_templates',
    '_hot',
    'attachments',
    '.history',
  };

  Directory get _templatesDir => Directory(p.join(root, '_templates'));

  /// Template notes from `{vault}/_templates/` (shallow).
  @override
  Future<List<Note>> loadTemplates() async {
    if (!_templatesDir.existsSync()) return [];
    final notes = <Note>[];
    await for (final e in _templatesDir.list(followLinks: false)) {
      if (e is File && e.path.toLowerCase().endsWith('.md')) {
        notes.add(await _readFile(e));
      }
    }
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  /// Project = first-level subfolder of the vault (minus reserved ones).
  @override
  Future<List<String>> listProjects() async {
    if (!exists) return [];
    final names = <String>[];
    await for (final e in _dir.list(followLinks: false)) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (name.startsWith('.') || _reservedDirs.contains(name)) continue;
      names.add(name);
    }
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  @override
  Future<void> createProject(String name) async {
    await Directory(p.join(root, name)).create(recursive: true);
  }

  /// Delete a project folder. Its notes are archived first (soft delete),
  /// then the folder with any leftovers is removed.
  @override
  Future<List<String>> deleteProject(String name) async {
    final dir = Directory(p.join(root, name));
    if (!dir.existsSync()) return const [];
    // List first, then move: renaming files out of a folder while it is
    // still being listed can skip entries.
    final notes = <File>[];
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is File && e.path.toLowerCase().endsWith('.md')) notes.add(e);
    }
    final shelved = <String>[];
    for (final file in notes) {
      shelved.add(await shelve(await _readFile(file), kArchiveFolder));
    }
    // Only reached when every note is safely in the archive; a failure
    // above leaves the folder (and the notes not yet moved) in place.
    await dir.delete(recursive: true);
    return shelved;
  }

  @override
  Future<void> renameProject(String name, String newName) async {
    final dest = Directory(p.join(root, newName));
    if (dest.existsSync()) {
      throw FileSystemException(
        tr('A folder with this name exists'),
        dest.path,
      );
    }
    await Directory(p.join(root, name)).rename(dest.path);
  }

  /// Project folder a note belongs to ('' when at the vault root).
  @override
  String projectOf(Note note) {
    final rel = p.relative(note.path, from: root);
    final parts = p.split(rel);
    return parts.length > 1 ? parts.first : '';
  }

  Directory _shelf(String folder) => Directory(p.join(root, folder));

  /// Moves [note]'s file into [dir] under the first free name there.
  Future<String> _moveTo(Note note, String dir) async {
    await Directory(dir).create(recursive: true);
    var dest = p.join(dir, p.basename(note.path));
    for (var i = 1; await File(dest).exists(); i++) {
      dest = p.join(dir, '${note.title} ($i).md');
    }
    final file = File(note.path);
    if (await file.exists()) {
      await file.rename(dest);
    } else {
      // Already gone from its place (another device): keep the text we have.
      await _replaceFile(File(dest), note.body);
    }
    return p.basename(dest);
  }

  @override
  Future<String> shelve(Note note, String folder) =>
      _moveTo(note, _shelf(folder).path);

  /// Loaded shallowly; a file that cannot be read right now is left out.
  @override
  Future<List<Note>> loadShelf(String folder) async {
    final dir = _shelf(folder);
    if (!dir.existsSync()) return [];
    final notes = <Note>[];
    await for (final e in dir.list(followLinks: false)) {
      final hidden = p.basename(e.path).startsWith('.');
      if (e is! File || hidden || !e.path.toLowerCase().endsWith('.md')) {
        continue;
      }
      try {
        notes.add(await _readFile(e));
      } on IOException {
        continue;
      }
    }
    notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    return notes;
  }

  @override
  Future<Note> move(Note note, String folder) async {
    final dir = folder.isEmpty ? root : p.join(root, folder);
    final name = await _moveTo(note, dir);
    return note.copyWith(
      path: p.join(dir, name),
      title: p.basenameWithoutExtension(name),
    );
  }

  File _fileAt(String relPath) =>
      File(p.joinAll([root, ...relPath.split('/')]));

  @override
  Future<String> readText(String relPath) async {
    final f = _fileAt(relPath);
    return await readTextFile(f) ?? '';
  }

  @override
  Future<void> writeText(String relPath, String content) =>
      _replaceFile(_fileAt(relPath), content);
}
