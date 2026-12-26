import '../models/note.dart';
import 'saf_vault_storage.dart';
import 'vault_storage.dart';

/// Notes put away on purpose.
const kArchiveFolder = '_archive';

/// Deleted notes. A dot-folder, so app versions that do not know it (and the
/// MCP server) skip it like any other hidden folder.
const kTrashFolder = '.trash';

/// Storage abstraction the [VaultController] talks to. Two implementations:
///
/// * [VaultStorage] — `dart:io` files, used on desktop (Windows/Linux/macOS).
/// * [SafVaultStorage] — Android Storage Access Framework, so the vault can
///   live in a user-picked, cloud-synced folder (e.g. Google Drive).
///
/// A vault is identified by [id]: a filesystem path on desktop, or a `content://`
/// tree URI on Android. [openBackend] picks the right implementation from [id].
abstract interface class VaultBackend {
  /// Vault identifier: a filesystem path or a `content://` tree URI.
  String get id;

  /// Whether the vault is reachable (exists on disk / permission still held).
  Future<bool> available();

  /// Every note. A file whose time and size still match the copy in [known]
  /// is not read again: that copy is returned as it is.
  Future<List<Note>> loadNotes({List<Note> known = const []});

  /// Titles of notes the last [loadNotes] could not read.
  List<String> get skipped;
  Future<Note> write(Note note);

  /// The note as it is on disk now, when its file's modification time (on
  /// Android: its text) differs from [note] — someone else may have written
  /// it. Null when it matches or the file is gone.
  Future<Note?> readIfChanged(Note note);

  /// Creates a note. An existing file is never replaced: when the name is
  /// taken on disk the title gets " (1)", " (2)"…, so read it off the result.
  Future<Note> create(String title, {String? subfolder, String? body});
  Future<Note> rename(Note note, String newTitle);
  Future<void> delete(Note note);
  Future<List<Note>> loadTemplates();
  Future<List<String>> listProjects();
  Future<void> createProject(String name);

  /// Deletes a project folder; its notes are put in the archive first.
  /// Returns the names they got there.
  Future<List<String>> deleteProject(String name);

  /// Rename a project folder; its notes move with it.
  Future<void> renameProject(String name, String newName);

  /// Project folder a note belongs to ('' when at the vault root).
  String projectOf(Note note);

  /// Soft delete: moves the note's file into [folder] ([kArchiveFolder] or
  /// [kTrashFolder]) and returns the file name it got there.
  Future<String> shelve(Note note, String folder);

  /// Notes lying in [folder] (see [shelve]).
  Future<List<Note>> loadShelf(String folder);

  /// Moves a note, shelved or not, into [folder] ('' for the vault root),
  /// under the first free name there. Returns it as it is there.
  Future<Note> move(Note note, String folder);

  /// A vault file by '/'-separated relative path; '' when it does not exist.
  Future<String> readText(String relPath);

  /// Write a vault file, creating parent folders as needed.
  Future<void> writeText(String relPath, String content);
}

/// True when [id] points at an Android SAF tree rather than a local path.
bool isSafId(String id) => id.startsWith('content://');

/// Pick the storage implementation for a vault [id].
VaultBackend openBackend(String id) =>
    isSafId(id) ? SafVaultStorage(id) : VaultStorage(id);

/// SAF note paths are encoded as `treeUri<sep>relPath` so a [Note] keeps a
/// single [Note.path] string while still carrying its tree URI. The separator
/// is a control char (U+0001) that never appears in a URI or a file path.
final String kSafSep = String.fromCharCode(1);

String encodeSafPath(String treeUri, String relPath) =>
    '$treeUri$kSafSep$relPath';

/// The relative path portion of a SAF [Note.path].
String safRelPath(String path) {
  final i = path.indexOf(kSafSep);
  return i < 0 ? path : path.substring(i + 1);
}
