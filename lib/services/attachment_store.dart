import 'dart:io';

import 'package:path/path.dart' as p;

import 'open_external.dart';

/// Files copied into `{vault}/attachments/` and referenced from note bodies
/// as standard markdown links: `[name](attachments/name.ext)`.
class AttachmentStore {
  AttachmentStore(this.vaultRoot);

  final String vaultRoot;

  /// A link to an attachment; the name may hold `(1)`.
  static final linkPattern = RegExp(
    r'!?\[[^\]\n]*\]\(attachments/((?:[^()\n]|\([^()\n]*\))+)\)\n?',
  );

  /// [name] as a link target. Brackets are written as codes too: Markdown
  /// would take a stray one for the end of the link.
  static String encodeName(String name) =>
      Uri.encodeComponent(name).replaceAll('(', '%28').replaceAll(')', '%29');

  /// The file name in a link target; a target that is not properly encoded
  /// (a bare `%`) is taken as it is.
  static String decodeName(String target) {
    try {
      return Uri.decodeComponent(target);
    } on ArgumentError {
      return target;
    } on FormatException {
      return target;
    }
  }

  Directory get _dir => Directory(p.join(vaultRoot, 'attachments'));

  /// Copy [sourcePath] into the attachments folder, de-duplicating the file
  /// name if needed. Returns the stored file name.
  Future<String> add(String sourcePath) async {
    final name = await _reserveName(p.basename(sourcePath));
    await File(sourcePath).copy(p.join(_dir.path, name));
    return name;
  }

  /// Write raw [bytes] (e.g. an image pasted from the clipboard, which has
  /// no source file to copy) under [suggestedName], de-duplicating the same
  /// way as [add]. Returns the stored file name.
  Future<String> addBytes(String suggestedName, List<int> bytes) async {
    final name = await _reserveName(suggestedName);
    await File(p.join(_dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// Picks a free file name in the attachments folder, appending " (n)"
  /// before the extension on a collision — shared by [add] and [addBytes].
  Future<String> _reserveName(String desiredName) async {
    await _dir.create(recursive: true);
    final base = p.basenameWithoutExtension(desiredName);
    final ext = p.extension(desiredName);
    var name = desiredName;
    var i = 1;
    while (await File(p.join(_dir.path, name)).exists()) {
      name = '$base (${i++})$ext';
    }
    return name;
  }

  /// Attachment file names referenced by [body], in order of appearance.
  static List<String> referencedIn(String body) =>
      linkPattern.allMatches(body).map((m) => decodeName(m.group(1)!)).toList();

  /// Removes the whole markdown reference (`![name](attachments/name)` or
  /// `[name](attachments/name)`) for [name] from [body], so a deleted
  /// attachment doesn't linger as a broken "missing" entry.
  static String stripLink(String body, String name) => body.replaceAllMapped(
    linkPattern,
    (m) => decodeName(m.group(1)!) == name ? '' : m.group(0)!,
  );

  String pathOf(String name) => p.join(_dir.path, name);

  Future<bool> exists(String name) => File(pathOf(name)).exists();

  Future<void> delete(String name) async {
    final f = File(pathOf(name));
    if (await f.exists()) await f.delete();
  }

  /// Open the attachment with the default application. A name that points
  /// outside the attachments folder is refused.
  Future<bool> open(String name) async {
    if (p.basename(name) != name || !await exists(name)) return false;
    return openExternally(pathOf(name));
  }

  /// Copy the attachment to a user-chosen [destPath] (from a save-location
  /// picker). Returns the saved path.
  Future<String> saveAs(String name, String destPath) async {
    await File(pathOf(name)).copy(destPath);
    return destPath;
  }
}
