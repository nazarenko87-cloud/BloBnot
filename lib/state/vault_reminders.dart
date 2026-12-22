part of 'vault_controller.dart';

/// Reminders: per-note, per-line (`{{remind:}}` tags) and the stand-alone
/// calendar events, plus the check that raises the "due" alert. The maps
/// themselves live in [VaultController].
extension VaultReminders on VaultController {
  /// True when the note has an active note-level or line reminder.
  bool hasAnyReminder(Note note) =>
      _reminders.containsKey(note.title) || note.lineReminders.isNotEmpty;

  Future<void> setReminder(String title, DateTime when) async {
    _reminders[title] = when;
    _notifyIfAlive();
    await _remindersFile?.sync();
  }

  Future<void> clearReminder(String title) async {
    if (_reminders.remove(title) != null) {
      _notifyIfAlive();
      await _remindersFile?.sync();
    }
  }

  /// Create a standalone reminder for [when] that isn't tied to any note
  /// (set from the dashboard calendar).
  Future<void> addEvent(String title, DateTime when) async {
    _events.add(
      CalendarEvent(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        when: when,
      ),
    );
    _notifyIfAlive();
    await _eventsFile?.sync();
  }

  Future<void> deleteEvent(String id) async {
    if (_events.isEmpty) return;
    final before = _events.length;
    _events = _events.where((e) => e.id != id).toList();
    if (_events.length == before) return;
    _notifyIfAlive();
    await _eventsFile?.sync();
  }

  @visibleForTesting
  void checkDueRemindersForTest() => _checkDueReminders();

  void _checkDueReminders() {
    if (_dueTitle != null) return; // one alert at a time
    final now = DateTime.now();
    for (final e in _reminders.entries) {
      if (e.value.isBefore(now)) {
        _dueTitle = e.key;
        _notifyIfAlive();
        return;
      }
    }
    for (final note in _notes) {
      if (note.lineReminders.any((t) => !t.isAfter(now))) {
        _dueTitle = note.title;
        _dueLineNote = note;
        _notifyIfAlive();
        return;
      }
    }
    for (final ev in _events) {
      if (ev.when.isBefore(now)) {
        _dueTitle = ev.title;
        _dueEventId = ev.id;
        _notifyIfAlive();
        return;
      }
    }
  }

  /// The note the due alert is about; null for a stand-alone reminder.
  Note? get dueReminderNote {
    if (_dueEventId != null) return null;
    final path = _dueLineNote?.path;
    for (final n in _notes) {
      if (path != null ? n.path == path : n.title == _dueTitle) return n;
    }
    return null;
  }

  /// Called by the UI after showing the due alert: clears the fired reminder,
  /// or moves it to [snoozeUntil].
  Future<void> dismissDueReminder({DateTime? snoozeUntil}) async {
    final title = _dueTitle;
    final lineNote = _dueLineNote;
    final eventId = _dueEventId;
    _dueTitle = null;
    _dueLineNote = null;
    _dueEventId = null;
    if (lineNote != null) {
      // The note may have been edited since the alert fired: change what it
      // says now.
      final latest = await _latest(lineNote.path);
      if (latest == null) return;
      final now = DateTime.now();
      final body = snoozeUntil == null
          ? LineReminders.stripDue(latest.body, now)
          : LineReminders.moveDue(latest.body, now, snoozeUntil);
      if (body != null) {
        _bufferEdit(latest.copyWith(body: body));
        _reloadCount++; // the note may be open in the editor
        await _flushPendingSave();
      }
    } else if (eventId != null) {
      _events = [
        for (final e in _events)
          if (e.id != eventId)
            e
          else if (snoozeUntil != null)
            CalendarEvent(id: e.id, title: e.title, when: snoozeUntil),
      ];
      await _eventsFile?.sync();
    } else if (title != null && _reminders.containsKey(title)) {
      if (snoozeUntil == null) {
        _reminders.remove(title);
      } else {
        _reminders[title] = snoozeUntil;
      }
      await _remindersFile?.sync();
    }
    _notifyIfAlive();
  }
}
