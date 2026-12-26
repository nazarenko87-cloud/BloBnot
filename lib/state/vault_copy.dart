part of 'vault_controller.dart';

/// The phone's own copy of the notes, for showing them at once on the next
/// start (see [NoteCopy]).
extension VaultCopy on VaultController {
  /// Brings the copy up to date, if anything changed since it was made. One
  /// at a time, so an older copy never lands on top of a newer one.
  Future<void> saveCopy() =>
      _copyWrites = _copyWrites.then((_) => _writeCopy());

  Future<void> _writeCopy() async {
    final id = _storage?.id;
    if (id == null || !isSafId(id) || !_copyOutdated) return;
    _copyOutdated = false;
    await NoteCopy(
      projects: [..._projects],
      notes: [for (final n in _notes) ?_asInFile(n)],
    ).save(id);
  }

  /// [note] as its file holds it, or null when it is not to be copied.
  Note? _asInFile(Note note) {
    if (isSecret(note.title)) return null;
    var known = note;
    if (_unsaved(note.path)) {
      final text = _synced[note.path];
      if (text == null) return null;
      // No file has this time, so the text is read again on the next start.
      known = note.copyWith(
        body: text,
        modified: DateTime.fromMillisecondsSinceEpoch(0),
      );
    }
    // A file the cloud has not fetched yet reads as empty. Remembering that
    // would keep showing the note empty.
    return known.body.isEmpty ? null : known;
  }
}
