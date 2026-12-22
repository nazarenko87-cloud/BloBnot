part of 'vault_controller.dart';

/// Notes put away (archive, trash) and the small vault files shared with
/// other PCs.
extension VaultShelf on VaultController {
  /// Soft delete: into the archive.
  Future<void> archiveNote(Note note) => _putAway(note, kArchiveFolder);

  /// Into the trash, from where it can be taken back. Gives the name of its
  /// file there, for [undoDelete].
  Future<String?> deleteNote(Note note) => _putAway(note, kTrashFolder);

  /// Takes the note just deleted out of the trash and opens it again.
  Future<void> undoDelete(String name) async {
    for (final note in await loadTrash()) {
      if ('${note.title}.md' != name) continue;
      final before = {for (final n in _notes) n.path};
      await restoreTrashed(note);
      for (final n in _notes) {
        if (!before.contains(n.path)) return select(n);
      }
      return;
    }
  }

  Future<String?> _putAway(Note note, String folder) async {
    final storage = _storage;
    if (storage == null) return null;
    // The last words typed go along.
    await _flushPendingSave();
    final latest = _notes.firstWhere(
      (n) => n.path == note.path,
      orElse: () => note,
    );
    final project = storage.projectOf(latest);
    final name = await _queueWrite(() => storage.shelve(latest, folder));
    await _dropNote(latest);
    await _rememberOrigins(folder, {name: project});
    return name;
  }

  Future<List<Note>> loadArchived() => _storage!.loadShelf(kArchiveFolder);
  Future<List<Note>> loadTrash() => _storage!.loadShelf(kTrashFolder);

  /// Puts a shelved note back into the folder it came from.
  Future<void> restoreArchived(Note note) => _restore(note, kArchiveFolder);
  Future<void> restoreTrashed(Note note) => _restore(note, kTrashFolder);

  Future<void> _restore(Note note, String folder) async {
    final origins = await _readOrigins(folder);
    final project = origins['${note.title}.md'] ?? '';
    await _queueWrite(() => _storage!.restore(note, subfolder: project));
    await reload();
  }

  Future<void> deleteForever(Note note) =>
      _queueWrite(() => _storage!.delete(note));

  static String _originsPath(String folder) => '$folder/.origins.json';

  /// Shelf file name → the project folder the note was in.
  Future<Map<String, String>> _readOrigins(String folder) async {
    try {
      final raw = jsonDecode(await _storage!.readText(_originsPath(folder)));
      if (raw is! Map) return {};
      return {
        for (final e in raw.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      };
    } on Exception {
      return {}; // no such file yet, or a damaged one: notes go to the root
    }
  }

  Future<void> _rememberOrigins(
    String folder,
    Map<String, String> added,
  ) async {
    if (added.isEmpty) return;
    try {
      final all = {...await _readOrigins(folder), ...added};
      await _storage!.writeText(_originsPath(folder), jsonEncode(all));
    } on Exception {
      // Only the folder to restore into is lost, never the note.
    }
  }

  /// Sets up the vault's shared small files, kept in [meta].
  void _shareFiles(String meta) {
    Map<String, bool> flags(Iterable<String> titles) => {
      for (final t in titles) t: true,
    };
    final settings = SettingsStore(meta);
    _settingsFile = SharedMap(
      file: settings.file,
      load: () async => (await settings.load()).toJson(),
      save: (data) => settings.save(VaultSettings.fromJson(data)),
      read: () => _settings.toJson(),
      apply: (data) => _settings = VaultSettings.fromJson(data),
    );
    final reminders = ReminderStore(meta);
    _remindersFile = SharedMap(
      file: reminders.file,
      load: reminders.load,
      save: reminders.save,
      read: () => _reminders,
      apply: (data) => _reminders = data,
    );
    SharedMap<bool> titles(
      PinnedStore store,
      Set<String> Function() read,
      void Function(Set<String> titles) apply,
    ) => SharedMap(
      file: store.file,
      load: () async => flags(await store.load()),
      save: (data) => store.save(data.keys.toSet()),
      read: () => flags(read()),
      apply: (data) => apply(data.keys.toSet()),
    );
    _pinnedFile = titles(PinnedStore(meta), () => _pinned, (t) => _pinned = t);
    _secretFile = titles(
      PinnedStore.secret(meta),
      () => _secret,
      (t) => _secret = t,
    );
    final colors = ProjectColorsStore(meta);
    _projectColorsFile = SharedMap(
      file: colors.file,
      load: colors.load,
      save: colors.save,
      read: () => _projectColors,
      apply: (data) => _projectColors = data,
    );
    final glyphs = GlyphStore(meta);
    _tagGlyphsFile = SharedMap(
      file: glyphs.tagsFile,
      load: glyphs.loadTagGlyphs,
      save: glyphs.saveTagGlyphs,
      read: () => _tagGlyphs,
      apply: (data) => _tagGlyphs = data,
    );
    _glyphsFile = SharedMap(
      file: glyphs.overridesFile,
      load: glyphs.loadOverrides,
      save: glyphs.saveOverrides,
      read: () => _glyphOverrides,
      apply: (data) => _glyphOverrides = data,
    );
    final events = CalendarEventStore(meta);
    _eventsFile = SharedMap(
      file: events.file,
      load: () async => {for (final e in await events.load()) e.id: e},
      save: (data) => events.save([...data.values]),
      read: () => {for (final e in _events) e.id: e},
      apply: (data) => _events = [...data.values],
    );
  }

  /// Takes in what another PC changed in the small files.
  Future<void> _refreshShared() async {
    for (final file in _sharedFiles) {
      try {
        await file.sync();
      } on IOException {
        // Locked right now; the next refresh or save gets it.
      }
    }
    try {
      final order = _projectOrderStore;
      if (order != null) _projectOrder = await order.load();
    } on IOException {
      // As above.
    }
  }
}
