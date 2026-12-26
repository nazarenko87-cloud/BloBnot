import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../l10n/tr.dart';
import '../models/calendar_event.dart';
import '../models/note.dart';
import '../services/calendar_event_store.dart';
import '../services/password_store.dart';
import '../services/glyph_store.dart';
import '../services/pinned_store.dart';
import '../services/project_colors_store.dart';
import '../services/project_order_store.dart';
import '../services/recent_store.dart';
import '../services/reminder_store.dart';
import '../services/settings_store.dart';
import '../services/shared_map.dart';
import '../services/meta_paths.dart';
import '../services/note_copy.dart';
import '../services/vault_backend.dart';
import '../utils/hot_tasks.dart';
import '../utils/line_reminders.dart';
import '../utils/properties.dart';

part 'vault_copy.dart';
part 'vault_hot_tasks.dart';
part 'vault_reminders.dart';
part 'vault_shelf.dart';
part 'vault_tabs.dart';

/// Whether an edit is not on disk yet, and why the last save failed.
typedef SaveStatus = ({bool dirty, String? error});

/// Single source of truth for the open vault: notes, selection, theme,
/// reminders and the launch-password lock.
///
/// Disk writes for the current note are debounced (800ms) so typing does not
/// hit the file system on every keystroke.
class VaultController extends ChangeNotifier {
  VaultController({PasswordStore? passwordStore})
    : passwordStore = passwordStore ?? PasswordStore();

  final PasswordStore passwordStore;

  VaultBackend? _storage;

  /// The small vault files a second PC may be writing too (see [SharedMap]).
  SharedMap<Object?>? _settingsFile;
  SharedMap<DateTime>? _remindersFile;
  SharedMap<bool>? _pinnedFile;
  SharedMap<bool>? _secretFile;
  SharedMap<int>? _projectColorsFile;
  SharedMap<String>? _tagGlyphsFile;
  SharedMap<String>? _glyphsFile;
  SharedMap<CalendarEvent>? _eventsFile;

  List<SharedMap<Object?>> get _sharedFiles => [
    ?_settingsFile,
    ?_remindersFile,
    ?_pinnedFile,
    ?_secretFile,
    ?_projectColorsFile,
    ?_tagGlyphsFile,
    ?_glyphsFile,
    ?_eventsFile,
  ];

  List<Note> _notes = [];
  Note? _current;
  VaultSettings _settings = const VaultSettings();
  bool _loading = false;
  bool _locked = false;
  Map<String, DateTime> _reminders = {};
  Set<String> _pinned = {};
  Set<String> _secret = {};
  List<String> _projects = [];
  Map<String, int> _projectColors = {};
  Map<String, String> _tagGlyphs = {};
  Map<String, String> _glyphOverrides = {};
  ProjectOrderStore? _projectOrderStore;
  List<String> _projectOrder = [];
  RecentStore? _recentStore;
  List<String> _recent = [];
  List<CalendarEvent> _events = [];

  /// Message from the last failed [openVault]/[reload], or null if the last
  /// attempt succeeded. The UI shows this instead of leaving [loading] stuck
  /// forever — a real risk for a SAF tree backed by a cloud provider (e.g.
  /// Google Drive), whose reads can throw on transient network errors.
  String? _openError;

  List<HotTask> _hot = [];
  int _hotSeq = 0;
  int? _lastCompletedHotId;

  /// Writes of `_hot/tasks.md` run one after another, so a fast run of
  /// clicks can never land an older snapshot on top of a newer one.
  Future<void> _hotWrites = Future.value();

  /// Text inserted into the open editor from outside it (the calculator's
  /// "Insert into note"). The editor listens; see [insertIntoNote].
  final _insertRequests = StreamController<String>.broadcast();

  /// Queued hot-task saves can finish after the app shut the controller down.
  bool _disposed = false;

  /// Paths of notes open as tabs, in tab order.
  final List<String> _openPaths = [];

  /// Title of a reminder that just came due — the UI shows it and calls
  /// [dismissDueReminder]. Null when nothing is due.
  String? _dueTitle;

  /// When the due alert came from a `{{remind:}}` tag, the note it lives in
  /// (dismissing strips the due tags from that note's body).
  Note? _dueLineNote;

  /// When the due alert came from a standalone calendar event (not tied to
  /// any note), its id (dismissing removes that event).
  String? _dueEventId;

  // A view, not a copy: this getter is read on every rebuild.
  List<Note> get notes => UnmodifiableListView(_notes);

  /// Notes the last load had to skip because their files could not be read.
  String? _loadWarning;
  String? get loadWarning => _loadWarning;

  void _noteSkipWarning() {
    final skipped = _storage?.skipped ?? const <String>[];
    _loadWarning = skipped.isEmpty
        ? null
        : tr(
            skipped.length == 1
                ? tr('Could not read {count} note: {names}')
                : tr('Could not read {count} notes: {names}'),
            {
              'count': skipped.length,
              'names':
                  '${skipped.take(5).join(', ')}'
                  '${skipped.length > 5 ? '…' : ''}',
            },
          );
  }

  Note? get current => _current;
  VaultSettings get settings => _settings;
  bool get loading => _loading;
  bool get hasVault => _storage != null;
  String? get vaultRoot => _storage?.id;
  bool get locked => _locked;
  String? get dueReminderTitle => _dueTitle;
  String? get openError => _openError;

  /// In-progress hot tasks, newest first.
  List<HotTask> get hotInProgress =>
      List.unmodifiable(_hot.where((t) => !t.isDone));

  /// Done hot tasks, most recently completed first.
  List<HotTask> get hotDone =>
      List.unmodifiable(sortDone(_hot.where((t) => t.isDone)));

  int get hotInProgressCount => _hot.where((t) => !t.isDone).length;

  /// The task completed last in this session, so the UI can highlight it.
  int? get lastCompletedHotId => _lastCompletedHotId;

  Stream<String> get insertRequests => _insertRequests.stream;

  DateTime? reminderFor(String title) => _reminders[title];
  bool isPinned(String title) => _pinned.contains(title);

  /// A secret note keeps its text hidden until asked for (see [toggleSecret]).
  bool isSecret(String title) => _secret.contains(title);

  /// All note-level reminders, keyed by note title (for calendar display).
  Map<String, DateTime> get reminders => Map.unmodifiable(_reminders);

  /// Standalone reminders not tied to any note (for calendar display).
  List<CalendarEvent> get events => List.unmodifiable(_events);
  List<String> get projects =>
      List.unmodifiable(ProjectOrderStore.applyOrder(_projects, _projectOrder));

  /// Asked for every note on every rebuild, so remembered by path.
  final Map<String, String> _projectByPath = {};
  String projectOf(Note note) =>
      _projectByPath[note.path] ??= _storage?.projectOf(note) ?? '';

  int? colorOf(String project) => _projectColors[project];

  /// Glyph medallion for a note: manual override wins, then the first
  /// body tag that has a mapped glyph, else null (letter fallback in UI).
  String? glyphFor(Note note) {
    final manual = _glyphOverrides[note.title];
    if (manual != null) return manual;
    for (final tag in note.tags) {
      final g = _tagGlyphs[tag];
      if (g != null) return g;
    }
    return null;
  }

  Future<void> setNoteGlyph(String title, String? glyph) async {
    if (glyph == null || glyph.isEmpty) {
      _glyphOverrides.remove(title);
    } else {
      _glyphOverrides[title] = glyph;
    }
    notifyListeners();
    await _glyphsFile?.sync();
  }

  Future<void> setTagGlyph(String tag, String? glyph) async {
    if (glyph == null || glyph.isEmpty) {
      _tagGlyphs.remove(tag.toLowerCase());
    } else {
      _tagGlyphs[tag.toLowerCase()] = glyph;
    }
    notifyListeners();
    await _tagGlyphsFile?.sync();
  }

  /// [newIndex] is already adjusted for the removed item (onReorderItem).
  Future<void> reorderProjects(int oldIndex, int newIndex) async {
    final ordered = [...projects];
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(newIndex, moved);
    _projectOrder = ordered;
    notifyListeners();
    await _projectOrderStore?.save(_projectOrder);
  }

  Future<void> setProjectColor(String project, int? colorIndex) async {
    if (colorIndex == null) {
      _projectColors.remove(project);
    } else {
      _projectColors[project] = colorIndex;
    }
    notifyListeners();
    await _projectColorsFile?.sync();
  }

  /// Notes whose body wiki-links to [title] (case-insensitive).
  List<Note> backlinksTo(String title) {
    final target = title.toLowerCase();
    return [
      for (final n in _backlinks[target] ?? const <Note>[])
        if (n.titleLower != target) n,
    ];
  }

  /// Which notes link to a (lower-cased) title. Built on first use after a
  /// change; the links of an unchanged note are remembered by the note.
  Map<String, List<Note>>? _backlinkIndex;
  Map<String, List<Note>> get _backlinks {
    final ready = _backlinkIndex;
    if (ready != null) return ready;
    final index = <String, List<Note>>{};
    for (final n in _notes) {
      for (final key in n.linkKeys) {
        (index[key] ??= []).add(n);
      }
    }
    return _backlinkIndex = index;
  }

  /// How many notes carry each tag, over the whole vault.
  Map<String, int>? _tagIndex;
  Map<String, int> get tagCounts {
    final ready = _tagIndex;
    if (ready != null) return ready;
    final counts = <String, int>{};
    for (final n in _notes) {
      for (final t in n.tags) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    return _tagIndex = counts;
  }

  /// The notes of every folder ('' is the vault's root), newest first.
  Map<String, List<Note>>? _folderIndex;
  Map<String, List<Note>> get notesByFolder {
    final ready = _folderIndex;
    if (ready != null) return ready;
    final index = <String, List<Note>>{};
    for (final n in _notes) {
      (index[projectOf(n)] ??= []).add(n);
    }
    for (final notes in index.values) {
      notes.sort((a, b) => b.modified.compareTo(a.modified));
    }
    return _folderIndex = index;
  }

  /// To be called whenever [_notes] changes.
  void _notesChanged() {
    _backlinkIndex = null;
    _tagIndex = null;
    _folderIndex = null;
    _copyOutdated = true;
  }

  /// The phone's copy of the notes no longer matches them (see [VaultCopy]).
  bool _copyOutdated = false;
  Future<void> _copyWrites = Future.value();

  Timer? _saveTimer;
  Timer? _retryTimer;
  Timer? _reminderTimer;

  static const _saveRetryDelay = Duration(seconds: 5);

  /// Edits buffered but not yet on disk, by note path. Keyed by note rather
  /// than "the current one", so switching notes — or a failed write — never
  /// sends an edit to the wrong file or drops it.
  final Map<String, Note> _pending = {};

  /// Paths of notes being written right now.
  final Set<String> _writing = {};

  /// Every write, move and delete of a note file goes through this one queue,
  /// so an older text can never land on top of a newer one and a deleted note
  /// is not written back.
  Future<void> _noteWrites = Future.value();

  Future<T> _queueWrite<T>(Future<T> Function() job) {
    final run = _noteWrites.then((_) => job());
    // Keep the queue alive after a failure; the caller still sees it.
    _noteWrites = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// [isDirty] and [saveError] for the icon in the note's header, which
  /// follows every keystroke without the rest of the window doing so.
  final ValueNotifier<SaveStatus> saveStatus = ValueNotifier((
    dirty: false,
    error: null,
  ));

  void _refreshSaveStatus() {
    if (!_disposed) saveStatus.value = (dirty: isDirty, error: _saveError);
  }

  /// True while an edit is not on disk yet.
  bool get isDirty => _pending.isNotEmpty || _writing.isNotEmpty;

  bool _unsaved(String path) =>
      _pending.containsKey(path) || _writing.contains(path);

  /// Disk text of a note as this app last read or wrote it. A file that no
  /// longer holds it was changed by someone else (another PC, the MCP server).
  final Map<String, String> _synced = {};

  String? _saveError;

  /// Why the last save failed, or null. The edit stays buffered and is
  /// retried; the UI shows this on the save indicator.
  String? get saveError => _saveError;

  String? _conflictNotice;

  /// Set when a note had also changed on disk and the other version was kept
  /// as a conflict copy. The UI shows it once and calls [clearConflictNotice].
  String? get conflictNotice => _conflictNotice;

  void clearConflictNotice() {
    if (_conflictNotice == null) return;
    _conflictNotice = null;
    notifyListeners();
  }

  /// On launch: engage the lock if a password is set, then reopen the
  /// last-used vault if it still exists.
  Future<void> bootstrap() async {
    try {
      // Independent reads: do them together.
      final lock = refreshLock();
      final last = await AppSettings.lastVault();
      await lock;
      if (last != null && await openBackend(last).available()) {
        await openVault(last);
      }
    } finally {
      _booting = false;
      _notifyIfAlive();
    }
  }

  /// True until the first [bootstrap] or [openVault] has finished, so the
  /// UI can wait quietly instead of flashing the "choose a folder" screen
  /// before the last vault has had a chance to open.
  bool _booting = true;
  bool get booting => _booting;

  ({String salt, String hash})? _pwRecord;

  /// Engage the lock when a password is currently set. Caches the salt+hash
  /// so [unlock] can verify synchronously (no disk I/O per attempt).
  Future<void> refreshLock() async {
    try {
      _pwRecord = await passwordStore.load();
      _lockUnknown = false;
      _locked = _pwRecord != null;
    } on IOException {
      // The settings file is there but could not be read. Whether a password
      // is set is unknown, so stay locked rather than let anyone in.
      _pwRecord = null;
      _lockUnknown = true;
      _locked = true;
    }
    _notifyIfAlive();
  }

  /// True when the password record could not be read (see [refreshLock]).
  bool _lockUnknown = false;

  /// Re-engage the lock (e.g. when hiding to tray) if a password is set.
  void lockNow() {
    if (_pwRecord == null) return;
    _locked = true;
    notifyListeners();
  }

  bool unlock(String password) {
    final rec = _pwRecord;
    if (_lockUnknown) {
      // Try the file again; this attempt cannot be checked against anything.
      unawaited(refreshLock());
      return false;
    }
    if (rec != null && PasswordStore.hashOf(password, rec.salt) != rec.hash) {
      return false;
    }
    _locked = false;
    notifyListeners();
    return true;
  }

  Future<void> openVault(String root) async {
    _loading = true;
    _openError = null;
    notifyListeners();
    // Let queued note and hot-task saves reach the vault they were made in.
    await _flushPendingSave();
    await _hotWrites;
    if (_pending.isNotEmpty) {
      // Leaving now would throw the unsaved text away.
      _loading = false;
      _saveError = tr(
        'Another vault was not opened: '
        '"{title}" is not saved yet',
        {'title': _pending.values.first.title},
      );
      notifyListeners();
      return;
    }
    _synced.clear();
    _projectByPath.clear();
    _createdPath = null;
    _saveError = null;
    try {
      _storage = openBackend(root);
      // Metadata lives alongside the vault on desktop, but app-private on
      // Android (a SAF content:// tree is not reachable via dart:io).
      final meta = await vaultMetaRoot(root);
      _openPaths.clear();
      _shareFiles(meta);
      _recentStore = RecentStore(meta);
      _projectOrderStore = ProjectOrderStore(meta);
      final copy = await NoteCopy.load(root);
      // Small reads that do not depend on each other: run them together
      // instead of one after another — on a cloud-synced folder each one is
      // a separate round trip. A store that cannot read its file throws, and
      // the open fails as a whole: carrying on with empty defaults is how a
      // briefly locked file used to get wiped by the next save.
      final loads = await Future.wait<Object?>([
        _projectOrderStore!.load(),
        _recentStore!.load(),
        if (copy == null) ...[
          _storage!.listProjects(),
          _storage!.loadNotes(),
        ] else ...[
          Future.value(copy.projects),
          Future.value(copy.notes),
        ],
        for (final f in _sharedFiles) f.open(),
      ]);
      _projectOrder = loads[0] as List<String>;
      _recent = loads[1] as List<String>;
      _projects = loads[2] as List<String>;
      _notes = [
        for (final n in loads[3] as List<Note>)
          // Marked secret after the copy was made.
          if (copy == null || !isSecret(n.title)) n,
      ];
      _notesChanged();
      _noteSkipWarning();
      _hot = [];
      _hotBaseline = {};
      _lastCompletedHotId = null;
      if (copy == null) await _loadHot();
      _current = _notes.isNotEmpty ? _notes.first : null;
      if (_current != null) _openPaths.add(_current!.path);
      await _restoreTabs(root);
      try {
        await AppSettings.setLastVault(root);
      } on IOException {
        // Not remembering the vault is no reason to fail opening it.
      }
      _reminderTimer?.cancel();
      _reminderTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _checkDueReminders(),
      );
      // What is shown now may be old: the files have the last word.
      unawaited(copy == null ? saveCopy() : reload());
    } catch (e) {
      _storage = null;
      _openError = tr('Could not open vault: {error}', {'error': e});
    } finally {
      _loading = false;
      _booting = false;
      notifyListeners();
    }
  }

  /// Bumped by every [reload], so an open editor knows the note under it may
  /// have been replaced by a newer copy from disk.
  int _reloadCount = 0;
  int get reloadCount => _reloadCount;

  /// Writes a buffered edit now instead of after the typing pause — for when
  /// the app goes to the background, where Android may stop it before the
  /// debounce timer fires.
  Future<void> flushPendingSave() => _flushPendingSave();

  /// Re-reads the vault from disk — picks up notes changed outside the app
  /// (e.g. edited directly on disk) without restarting BloBnot. Flushes any
  /// pending debounced save first so in-progress typing isn't discarded.
  ///
  /// One at a time: a second one starting would forget what was edited while
  /// the first was still reading.
  Future<void> reload() {
    final before = _reloading;
    final run = before == null ? _reload() : before.then((_) => _reload());
    final tail = run.then<void>((_) {}, onError: (Object _) {});
    _reloading = tail;
    unawaited(
      tail.whenComplete(() {
        if (!identical(_reloading, tail)) return;
        _reloading = null;
        _notifyIfAlive();
      }),
    );
    return run;
  }

  Future<void>? _reloading;

  /// True while the notes are being compared with the files.
  bool get refreshing => _reloading != null;

  Future<void> _reload() async {
    final storage = _storage;
    if (storage == null) return;
    // Asked for first: they do not wait for the notes.
    final hot = _loadHot().then((_) => _notifyIfAlive());
    await _flushPendingSave();
    _reloadCount++;
    _touched.clear();
    _removed.clear();
    try {
      final projects = await storage.listProjects();
      final loaded = await storage.loadNotes(
        // An edit not saved yet still has the old file's time: such a note
        // must not pass for what the file holds.
        known: [
          for (final n in _notes)
            if (!_unsaved(n.path)) n,
        ],
      );
      if (!identical(storage, _storage)) return; // another vault was opened
      // Reading a cloud folder takes a while. What was typed, created or
      // deleted here meanwhile is newer than what was read.
      loaded.removeWhere((n) => _removed.contains(n.path));
      for (final path in {..._touched, ..._pending.keys, ..._writing}) {
        final mine = _notes.indexWhere((n) => n.path == path);
        if (mine < 0) continue;
        final at = loaded.indexWhere((n) => n.path == path);
        if (at >= 0) {
          loaded[at] = _notes[mine];
        } else {
          loaded.add(_notes[mine]);
        }
      }
      loaded.sort((a, b) => a.titleLower.compareTo(b.titleLower));
      // What was just read is what the files hold now.
      _synced.removeWhere((path, _) => !_unsaved(path));
      _projects = projects;
      _notes = loaded;
      _notesChanged();
      _noteSkipWarning();
      await hot;
      await _refreshShared();
      if (_current != null) {
        _current = _notes.firstWhere(
          (n) => n.path == _current!.path,
          // Moved to another folder elsewhere: go along with it.
          orElse: () => _notes.firstWhere(
            (n) => n.title == _current!.title,
            orElse: () => _notes.isNotEmpty ? _notes.first : _current!,
          ),
        );
      }
      _openError = null;
      unawaited(saveCopy());
    } catch (e) {
      _openError = tr('Could not refresh vault: {error}', {'error': e});
    } finally {
      _notifyIfAlive();
    }
  }

  /// Paths written, and paths that went away, since the last [reload] began.
  final Set<String> _touched = {};
  final Set<String> _removed = {};

  /// The note made last in this session, until another one is opened: it is
  /// shown for writing rather than reading.
  String? _createdPath;
  String? get createdPath => _createdPath;

  /// Counts notes opened by the user, so the window can leave an outside
  /// file it is showing.
  int _selections = 0;
  int get selections => _selections;

  void select(Note note) {
    unawaited(_flushPendingSave());
    _current = note;
    _selections++;
    if (_createdPath != note.path) _createdPath = null;
    _touchRecent(note);
    if (!_openPaths.contains(note.path)) _openPaths.add(note.path);
    final now = DateTime.now();
    // v1.3 behaviour: opening a note after its reminder passed clears it —
    // both the note-level reminder and any overdue {{remind:}} line tags.
    final due = _reminders[note.title];
    if (due != null && due.isBefore(now)) {
      _reminders.remove(note.title);
      _background(_remindersFile?.sync());
    }
    final stripped = LineReminders.stripDue(note.body, now);
    if (stripped != null) {
      _bufferEdit(note.copyWith(body: stripped));
      unawaited(_flushPendingSave());
    } else {
      unawaited(_refreshFromDisk(note));
    }
    notifyListeners();
  }

  /// Update the current note's body in memory and schedule a debounced save.
  void editCurrentBody(String body) {
    if (_current == null) return;
    // The editor already shows the text. Everything else that watches this
    // controller — the note list, tabs, backlinks, graph — is told once the
    // typing pauses and the text is saved, not on every keystroke.
    _bufferEdit(_current!.copyWith(body: body));
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _flushPendingSave);
  }

  /// Runs a small bookkeeping save (recent list, a cleared reminder) without
  /// waiting for it. A failure here is not worth interrupting the user and
  /// must not surface as an unhandled error; the next change saves again.
  void _background(Future<Object?>? save) {
    if (save == null) return;
    unawaited(
      save.then<void>(
        (_) {},
        onError: (Object e, StackTrace s) {
          // Android folder access fails with a PlatformException.
          if (e is! Exception) Error.throwWithStackTrace(e, s);
        },
      ),
    );
  }

  /// Puts [edited] in memory and queues it for the next save.
  void _bufferEdit(Note edited) {
    final idx = _notes.indexWhere((n) => n.path == edited.path);
    // The text before the first edit is what the file held.
    if (idx >= 0) _synced.putIfAbsent(edited.path, () => _notes[idx].body);
    if (idx >= 0) _notes[idx] = edited;
    if (_current?.path == edited.path) _current = edited;
    _pending[edited.path] = edited;
    _touched.add(edited.path);
    _notesChanged();
    _refreshSaveStatus();
  }

  Future<void> _flushPendingSave() {
    _saveTimer?.cancel();
    _retryTimer?.cancel();
    // Nothing new to write, but an earlier write may still be running.
    if (_pending.isEmpty || _storage == null) return _noteWrites;
    return _queueWrite(_writePending);
  }

  Future<void> _writePending() async {
    final storage = _storage;
    if (storage == null) return;
    Object? failure;
    for (final path in [..._pending.keys]) {
      // The newest text, not the one that was there when the write was asked
      // for; gone when the note was deleted meanwhile.
      final note = _pending.remove(path);
      if (note == null) continue;
      _writing.add(path);
      try {
        await _keepExternalEdit(storage, note);
        _applySaved(await _write(storage, note));
      } on Exception catch (e) {
        failure = e;
        // An edit typed since is newer; keep that one.
        _pending.putIfAbsent(path, () => note);
      } finally {
        _writing.remove(path);
      }
    }
    if (failure != null) {
      _saveError = tr('Not saved: {error}', {'error': failure});
      if (!_disposed) _retryTimer = Timer(_saveRetryDelay, _flushPendingSave);
    } else if (_pending.isEmpty) {
      _saveError = null;
    }
    // dispose() flushes a pending edit and does not wait for it; by the time
    // the write lands there may be nobody left to notify.
    _notifyIfAlive(); // flip the save indicator back to "Saved"
  }

  /// Writes [note] and records its text as what the file now holds.
  Future<Note> _write(VaultBackend storage, Note note) async {
    final saved = await storage.write(note);
    _synced[saved.path] = saved.body;
    return saved;
  }

  /// Takes a finished write into memory without undoing text typed while
  /// it was in flight: a newer body only gets the new file time.
  void _applySaved(Note saved) {
    Note merge(Note n) =>
        n.body == saved.body ? saved : n.copyWith(modified: saved.modified);
    final idx = _notes.indexWhere((n) => n.path == saved.path);
    if (idx >= 0) _notes[idx] = merge(_notes[idx]);
    if (_current?.path == saved.path) _current = merge(_current!);
    final queued = _pending[saved.path];
    if (queued != null) _pending[saved.path] = merge(queued);
    _touched.add(saved.path);
    _notesChanged();
  }

  /// Before [note] overwrites its file: if someone else changed the file
  /// since this app last read or wrote it, keep their text as a conflict
  /// copy next to it, so neither version is lost.
  Future<void> _keepExternalEdit(VaultBackend storage, Note note) async {
    final disk = await storage.readIfChanged(note);
    final known = _synced[note.path];
    if (disk == null || known == null) return;
    if (disk.body == known || disk.body == note.body) return;
    final folder = storage.projectOf(note);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}-${two(now.minute)}';
    final copy = await storage.create(
      uniqueNoteTitle('${note.title} (conflict $stamp)', subfolder: folder),
      subfolder: folder.isEmpty ? null : folder,
      body: disk.body,
    );
    _notes
      ..add(copy)
      ..sort((a, b) => a.titleLower.compareTo(b.titleLower));
    _touched.add(copy.path);
    _notesChanged();
    _conflictNotice = tr(
      '"{title}" was also changed elsewhere — '
      'that version is kept as "{copy}"',
      {'title': note.title, 'copy': copy.title},
    );
  }

  /// When a note is opened, take a newer copy of it from disk (written by
  /// another device or app) — unless it has unsaved edits here.
  Future<void> _refreshFromDisk(Note note) async {
    final storage = _storage;
    if (storage == null || _unsaved(note.path)) return;
    final Note? disk;
    try {
      disk = await storage.readIfChanged(note);
    } on Exception {
      return; // the copy in memory is still usable
    }
    if (disk == null || !identical(storage, _storage)) return;
    if (_unsaved(note.path)) return;
    final idx = _notes.indexWhere((n) => n.path == note.path);
    if (idx < 0 || _notes[idx].body != note.body) return;
    _notes[idx] = disk;
    _touched.add(disk.path);
    _notesChanged();
    _synced[disk.path] = disk.body;
    if (_current?.path == disk.path) _current = disk;
    if (disk.body != note.body) {
      _reloadCount++; // the editor re-reads the text
      _notifyIfAlive();
    }
  }

  /// Every field name used in the vault, most used first (ties by name).
  List<String> get propertyKeys {
    final counts = <String, int>{};
    final spelling = <String, String>{};
    for (final n in _notes) {
      for (final k in n.properties.keys) {
        final lower = k.toLowerCase();
        counts[lower] = (counts[lower] ?? 0) + 1;
        spelling.putIfAbsent(lower, () => k);
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return [for (final k in keys) spelling[k]!];
  }

  /// The note at [path] with anything another device wrote to it since it was
  /// read here; null when there is no such note.
  Future<Note?> _latest(String path) async {
    Note? find() {
      for (final n in _notes) {
        if (n.path == path) return n;
      }
      return null;
    }

    final note = find();
    if (note != null) await _refreshFromDisk(note);
    return find();
  }

  /// Change one field of a note. An empty [value] removes the field. Used by
  /// the table view, where the note is not open in the editor.
  Future<void> setNoteProperty(String path, String key, String value) async {
    if (_storage == null) return;
    if (_unsaved(path)) await _flushPendingSave();
    final note = await _latest(path);
    if (note == null) return;
    final body = setProperty(note.body, key, value);
    if (body == note.body) return;
    _bufferEdit(note.copyWith(body: body));
    _reloadCount++; // the note may be the one open in the editor
    _notifyIfAlive();
    await _flushPendingSave();
  }

  /// Templates are `.md` files in `{vault}/_templates/`.
  Future<List<Note>> loadTemplates() => _storage!.loadTemplates();

  /// A title that can be a file name and does not clash with a note already
  /// in [subfolder]: characters no file system accepts are replaced, and a
  /// clash gets " (1)", " (2)"… Clashes compare case-insensitively, because
  /// Windows and Google Drive treat "Plan.md" and "plan.md" as one file.
  String uniqueNoteTitle(String wanted, {String? subfolder}) {
    // A trailing dot or space is dropped by Windows, making another clash.
    var base = _cleanTitle(wanted);
    if (base.isEmpty) base = 'Untitled';
    final folder = subfolder ?? '';
    final taken = {
      for (final n in _notes)
        if ((_storage?.projectOf(n) ?? '') == folder) n.title.toLowerCase(),
    };
    var title = base;
    var i = 1;
    while (taken.contains(title.toLowerCase())) {
      title = '$base (${i++})';
    }
    return title;
  }

  /// Creates a note. The title is made unique first — writing to an existing
  /// title's file would silently replace that note.
  Future<Note> createNote(
    String title, {
    String? subfolder,
    String? body,
  }) async {
    final unique = uniqueNoteTitle(title, subfolder: subfolder);
    final note = await _storage!.create(
      unique,
      subfolder: subfolder,
      body: body,
    );
    _notes.add(note);
    _notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    _touched.add(note.path);
    _removed.remove(note.path);
    _notesChanged();
    _current = note;
    _createdPath = note.path;
    _selections++;
    if (!_openPaths.contains(note.path)) _openPaths.add(note.path);
    _touchRecent(note);
    notifyListeners();
    return note;
  }

  /// Takes a note that left the vault out of the list.
  Future<void> _dropNote(Note note) async {
    _pending.remove(note.path);
    _removed.add(note.path);
    _touched.remove(note.path);
    _synced.remove(note.path);
    _notes.removeWhere((n) => n.path == note.path);
    _notesChanged();
    if (_current?.path == note.path) {
      _current = _notes.isNotEmpty ? _notes.first : null;
    }
    try {
      await _forgetNoteBookkeeping(note);
    } finally {
      _notifyIfAlive();
    }
  }

  /// Drop every title/path-keyed record for a note that is leaving the vault
  /// (deleted or archived): open tabs, recents, pin, note-level reminder,
  /// manual glyph override. Without this a note recreated with the same
  /// title would silently inherit stale pin/glyph/reminder state.
  Future<void> _forgetNoteBookkeeping(Note note) async {
    _openPaths.remove(note.path);
    _recent.remove(note.title);
    if (_pinned.remove(note.title)) await _pinnedFile?.sync();
    if (_secret.remove(note.title)) await _secretFile?.sync();
    if (_reminders.remove(note.title) != null) {
      await _remindersFile?.sync();
    }
    if (_glyphOverrides.remove(note.title) != null) {
      await _glyphsFile?.sync();
    }
  }

  /// Makes a folder and returns its name, or null when [wanted] cannot be the
  /// name of one (empty, or kept for the vault's own files).
  Future<String?> createProject(String wanted) async {
    final name = _cleanTitle(wanted);
    if (name.isEmpty) return null;
    await _storage!.createProject(name);
    _projects = await _storage!.listProjects();
    notifyListeners();
    for (final p in _projects) {
      if (p.toLowerCase() == name.toLowerCase()) return p;
    }
    return null;
  }

  /// Moves a note into [folder] ('' for the vault's root). A note of the same
  /// name there makes it "Title (1)"; pin, reminder, glyph and the open tab
  /// follow the note.
  Future<void> moveNote(Note note, String folder) async {
    await _reloading; // the list may still be an old one
    // The last words typed go along.
    await _flushPendingSave();
    final latest = _notes.firstWhere(
      (n) => n.path == note.path,
      orElse: () => note,
    );
    if (projectOf(latest) == folder) return;
    final moved = await _queueWrite(() => _storage!.move(latest, folder));
    // The copy an earlier, interrupted move left there is this note now.
    _notes.removeWhere((n) => n.path == moved.path);
    _removed.remove(moved.path);
    _moveNoteBookkeeping(latest, moved);
    if (moved.title != latest.title) {
      _background(_pinnedFile?.sync());
      _background(_secretFile?.sync());
      _background(_remindersFile?.sync());
      _background(_glyphsFile?.sync());
      _background(_recentStore?.save(_recent));
    }
    _notifyIfAlive();
  }

  /// Rename a note (its file). Returns the renamed note, or null when
  /// [wanted] is empty or already the note's title. A leading `# Old title`
  /// heading is renamed too, and pin/reminder/glyph/recent records follow
  /// the note, and `[[links]]` to it in other notes are rewritten.
  Future<Note?> renameNote(Note note, String wanted) async {
    await _reloading; // a name taken elsewhere may not be in the list yet
    await _flushPendingSave();
    final latest = _notes.firstWhere(
      (n) => n.path == note.path,
      orElse: () => note,
    );
    final cleaned = _cleanTitle(wanted);
    if (cleaned.isEmpty || cleaned == latest.title) return null;
    final folder = _storage!.projectOf(latest);
    final title = cleaned.toLowerCase() == latest.title.toLowerCase()
        ? cleaned
        : uniqueNoteTitle(cleaned, subfolder: folder);
    var renamed = await _queueWrite(() => _storage!.rename(latest, title));
    // The file has moved. Point the list, the tabs and the bookkeeping at
    // the new path before anything else can fail: otherwise a later error
    // would leave them on the old path, and the next save would quietly
    // re-create the old file beside the renamed one.
    _moveNoteBookkeeping(latest, renamed);
    try {
      final lines = renamed.body.split('\n');
      if (lines.first.trim() == '# ${latest.title}') {
        lines[0] = '# $title';
        // Through the ordinary save, so a failed write is kept and retried.
        _bufferEdit(renamed.copyWith(body: lines.join('\n')));
        await _flushPendingSave();
        renamed = _notes.firstWhere(
          (n) => n.path == renamed.path,
          orElse: () => renamed,
        );
      }
      await _relinkNotes(latest.title, title, skipPath: renamed.path);
    } finally {
      // Whatever happened above, the titles in these files did change.
      _background(_pinnedFile?.sync());
      _background(_secretFile?.sync());
      _background(_remindersFile?.sync());
      _background(_glyphsFile?.sync());
      _background(_recentStore?.save(_recent));
      _notifyIfAlive();
    }
    return renamed;
  }

  /// Point `[[from]]`, `[[from|alias]]` and `[[from#heading]]` at [to] in
  /// every note that links there (matched case-insensitively, as links are).
  Future<void> _relinkNotes(
    String from,
    String to, {
    required String skipPath,
  }) async {
    final link = RegExp(
      r'\[\[\s*' + RegExp.escape(from) + r'\s*(?=[\]|#])',
      caseSensitive: false,
    );
    final target = from.toLowerCase();
    final linking = [
      for (final n in _notes)
        if (n.path != skipPath && n.linkKeys.contains(target)) n.path,
    ];
    for (final path in linking) {
      final n = await _latest(path);
      if (n == null) continue;
      final body = n.body.replaceAll(link, '[[$to');
      if (body != n.body) _bufferEdit(n.copyWith(body: body));
    }
    if (linking.isEmpty) return;
    _reloadCount++; // the open note may be one of them
    await _flushPendingSave();
  }

  void _moveNoteBookkeeping(Note from, Note to) {
    final i = _notes.indexWhere((n) => n.path == from.path);
    if (i >= 0) _notes[i] = to;
    _removed.add(from.path);
    _touched
      ..remove(from.path)
      ..add(to.path);
    _notesChanged();
    final known = _synced.remove(from.path);
    if (known != null) _synced[to.path] = known;
    // Typed while the file was being renamed.
    final typed = _pending.remove(from.path);
    if (typed != null) {
      _pending[to.path] = typed.copyWith(path: to.path, title: to.title);
    }
    _notes.sort((a, b) => a.titleLower.compareTo(b.titleLower));
    if (_current?.path == from.path) _current = to;
    final tab = _openPaths.indexOf(from.path);
    if (tab >= 0) _openPaths[tab] = to.path;
    final old = from.title;
    final now = to.title;
    final r = _recent.indexOf(old);
    if (r >= 0) _recent[r] = now;
    if (_pinned.remove(old)) _pinned.add(now);
    if (_secret.remove(old)) _secret.add(now);
    final due = _reminders.remove(old);
    if (due != null) _reminders[now] = due;
    final glyph = _glyphOverrides.remove(old);
    if (glyph != null) _glyphOverrides[now] = glyph;
  }

  /// Rename a project folder. Returns false when the name is empty,
  /// unchanged or taken by another project.
  Future<bool> renameProject(String name, String wanted) async {
    final newName = _cleanTitle(wanted);
    if (newName.isEmpty || newName == name) return false;
    await _reloading; // see renameNote
    final clash = _projects.any(
      (p) => p != name && p.toLowerCase() == newName.toLowerCase(),
    );
    if (clash) return false;
    await _flushPendingSave();
    final currentRel = _current == null ? null : _storage!.projectOf(_current!);
    final currentTitle = _current?.title;
    await _queueWrite(() => _storage!.renameProject(name, newName));
    _projectByPath.clear();
    _synced.clear();
    final colour = _projectColors.remove(name);
    if (colour != null) _projectColors[newName] = colour;
    final order = _projectOrder.indexOf(name);
    if (order >= 0) _projectOrder[order] = newName;
    await _projectColorsFile?.sync();
    await _projectOrderStore?.save(_projectOrder);
    _openPaths.clear();
    await reload();
    if (currentRel == name) {
      for (final n in _notes) {
        if (n.title == currentTitle && _storage!.projectOf(n) == newName) {
          _current = n;
          _openPaths.add(n.path);
          break;
        }
      }
      notifyListeners();
    }
    return true;
  }

  /// A title/folder name that is safe as a file name on every platform.
  static String _cleanTitle(String wanted) => wanted
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');

  /// Delete a project folder; its notes go to the archive first.
  Future<void> deleteProject(String name) async {
    await _flushPendingSave();
    try {
      final names = await _queueWrite(() => _storage!.deleteProject(name));
      await _rememberOrigins(kArchiveFolder, {for (final n in names) n: name});
      _projectColors.remove(name);
      _projectOrder.remove(name);
      await _projectColorsFile?.sync();
      await _projectOrderStore?.save(_projectOrder);
    } finally {
      // Also after a failure: some notes may already be in the archive, and
      // the list must show what is really left. Running the delete again
      // finishes the job — archived notes are moved, never copied twice.
      await reload();
      if (_current != null && !_notes.any((n) => n.path == _current!.path)) {
        _current = _notes.isNotEmpty ? _notes.first : null;
        _notifyIfAlive();
      }
    }
  }

  Future<void> togglePin(String title) async {
    if (!_pinned.remove(title)) _pinned.add(title);
    notifyListeners();
    await _pinnedFile?.sync();
  }

  Future<void> toggleSecret(String title) async {
    if (!_secret.remove(title)) _secret.add(title);
    notifyListeners();
    await _secretFile?.sync();
    _copyOutdated = true;
    await saveCopy();
  }

  Future<void> setTheme({
    String? mode,
    String? style,
    int? accent,
    String? glyphStyle,
    double? editorScale,
    bool? livePreview,
    bool? readableWidth,
    bool? lineNumbers,
    bool? openForReading,
    String? layout,
    String? language,
  }) async {
    _settings = _settings.copyWith(
      themeMode: mode,
      themeStyle: style,
      accentIndex: accent,
      glyphStyle: glyphStyle,
      editorScale: editorScale,
      livePreview: livePreview,
      readableWidth: readableWidth,
      lineNumbers: lineNumbers,
      openForReading: openForReading,
      layout: layout,
      language: language,
    );
    notifyListeners();
    await _settingsFile?.sync();
  }

  /// Open tabs and the shown note, per vault, as they were at the last
  /// change — so the next start opens where you left off.
  static const _tabsFile = 'tabs';
  String? _savedTabs;
  Future<void> _tabsWrite = Future.value();

  @override
  void notifyListeners() {
    super.notifyListeners();
    _refreshSaveStatus();
    _saveTabsIfChanged();
  }

  @override
  void dispose() {
    _flushPendingSave();
    _saveTimer?.cancel();
    _retryTimer?.cancel();
    _reminderTimer?.cancel();
    _insertRequests.close();
    _disposed = true;
    saveStatus.dispose();
    super.dispose();
  }

  // --- insert from outside the editor ---

  /// Put [text] into the current note: at the caret when the editor is on
  /// screen, otherwise on a new line at the end. False when no note is open.
  bool insertIntoNote(String text) {
    final note = _current;
    if (note == null) return false;
    if (_insertRequests.hasListener) {
      _insertRequests.add(text);
    } else {
      final body = note.body;
      final sep = body.isEmpty || body.endsWith('\n') ? '' : '\n';
      editCurrentBody('$body$sep$text');
    }
    return true;
  }

  // --- hot tasks ---

  String? _hotError;

  /// Why `_hot/tasks.md` could not be read, if it could not. Notes still
  /// open — the hot tasks file is never allowed to block the vault.
  String? get hotError => _hotError;

  /// Lines of `tasks.md` as this app last read or wrote them — anything else
  /// found there on the next save was changed by someone else.
  Set<String> _hotBaseline = {};

  /// Bumped on every in-app change, so a load that finishes after the user
  /// already changed something does not overwrite that change.
  int _hotGeneration = 0;

  /// Every read-modify-write of the hot files goes through this one queue:
  /// loading, archiving and saving can then never interleave.
  Future<void> _queueHot(Future<void> Function() job) {
    final run = _hotWrites.then((_) => job());
    // Keep the queue alive after a failure; the caller still sees it.
    _hotWrites = run.catchError((Object _) {});
    return run;
  }

  void _notifyIfAlive() {
    if (!_disposed) notifyListeners();
  }
}
