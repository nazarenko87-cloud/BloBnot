import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'safe_file.dart';

/// [mine] and [theirs] both started from [base]: takes every change either
/// side made. Where both changed the same key, [mine] wins.
Map<String, V> mergeChanges<V>({
  required Map<String, V> base,
  required Map<String, V> mine,
  required Map<String, V> theirs,
}) {
  final merged = {...theirs};
  for (final key in {...base.keys, ...mine.keys}) {
    final value = mine[key];
    if (value == base[key]) continue; // not changed here
    if (value == null) {
      merged.remove(key);
    } else {
      merged[key] = value;
    }
  }
  return merged;
}

/// Keeps a small vault file (pins, reminders…) in step with a second PC that
/// has the same vault open: a save folds in what the file says now instead
/// of writing this app's whole copy over it.
class SharedMap<V> {
  SharedMap({
    required this.file,
    required this.load,
    required this.save,
    required this.read,
    required this.apply,
  });

  final File file;
  final Future<Map<String, V>> Function() load;
  final Future<void> Function(Map<String, V> data) save;

  /// The controller's copy, read and replaced.
  final Map<String, V> Function() read;
  final void Function(Map<String, V> merged) apply;

  /// What the file held when this app last read or wrote it.
  Map<String, V> _base = {};
  Future<void> _queue = Future.value();

  /// The first read of the file, when the vault opens.
  Future<void> open() async {
    final loaded = await load();
    _base = loaded;
    apply({...loaded});
  }

  /// Folds changes from the file into the app's copy and writes the result
  /// if the file does not hold it yet. True when the app's copy changed.
  Future<bool> sync() {
    final run = _queue.then((_) => _syncNow());
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<bool> _syncNow() async {
    // A missing or half-synced file is no sign that everything was removed.
    final theirs = await holdsJson(file) ? await load() : null;
    final mine = {...read()};
    final merged = mergeChanges(
      base: _base,
      mine: mine,
      theirs: theirs ?? _base,
    );
    final changed = !mapEquals(merged, mine);
    if (changed) apply({...merged});
    if (theirs == null
        ? !mapEquals(merged, _base)
        : !mapEquals(merged, theirs)) {
      await save(merged);
    }
    _base = merged;
    return changed;
  }
}
