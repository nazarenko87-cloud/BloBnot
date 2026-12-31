import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../state/vault_controller.dart';
import 'note_list.dart' show noteStampLabel;
import 'tabler_icons.dart';

/// The archive and the trash: notes put away, to be taken back or, from
/// here only, deleted for good.
Future<void> showArchiveDialog(BuildContext context, {bool trash = false}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ShelfDialog(trash: trash),
    );

class _ShelfDialog extends StatefulWidget {
  const _ShelfDialog({required this.trash});

  final bool trash;

  @override
  State<_ShelfDialog> createState() => _ShelfDialogState();
}

class _ShelfDialogState extends State<_ShelfDialog> {
  late bool _trash = widget.trash;
  List<Note>? _notes;
  String? _error;
  bool _busy = false;

  VaultController get _controller => context.read<VaultController>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final trash = _trash;
    try {
      final notes = await (trash
          ? _controller.loadTrash()
          : _controller.loadArchived());
      if (!mounted || trash != _trash) return;
      setState(() {
        _notes = notes..sort((a, b) => b.modified.compareTo(a.modified));
        _error = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Runs one action at a time and shows the list as it is afterwards.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? error;
    try {
      await action();
    } on Exception catch (e) {
      error = '$e';
    }
    await _load();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error ?? _error;
    });
  }

  Future<void> _deleteForever(List<Note> notes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          notes.length == 1
              ? tr('Delete "{title}" forever?', {'title': notes.single.title})
              : tr('Delete all {n} notes in the trash forever?', {
                  'n': notes.length,
                }),
        ),
        content: Text(tr('This cannot be undone.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const Key('confirm-delete-forever'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete forever')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      for (final note in notes) {
        await _controller.deleteForever(note);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    return AlertDialog(
      title: SegmentedButton<bool>(
        segments: [
          ButtonSegment(
            value: false,
            icon: const Icon(TablerIcons.archive, size: 18),
            label: Text(tr('Archive')),
          ),
          ButtonSegment(
            value: true,
            icon: const Icon(TablerIcons.trash, size: 18),
            label: Text(tr('Trash')),
          ),
        ],
        selected: {_trash},
        showSelectedIcon: false,
        onSelectionChanged: (s) {
          setState(() {
            _trash = s.first;
            _notes = null;
          });
          _load();
        },
      ),
      content: SizedBox(
        width: 460,
        height: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Expanded(
              child: notes == null
                  ? const SizedBox.shrink()
                  : notes.isEmpty
                  ? Center(
                      child: Text(
                        _trash
                            ? tr('The trash is empty.')
                            : tr('The archive is empty.'),
                      ),
                    )
                  : ListView.builder(
                      itemCount: notes.length,
                      itemBuilder: (context, i) => _tile(notes[i]),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (_trash && notes != null && notes.isNotEmpty)
          TextButton(
            onPressed: _busy ? null : () => _deleteForever(notes),
            child: Text(tr('Empty the trash')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
      ],
    );
  }

  Widget _tile(Note note) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(note.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(noteStampLabel(note.modified, DateTime.now())),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr('Put back'),
          icon: const Icon(TablerIcons.restore, size: 20),
          onPressed: _busy
              ? null
              : () => _run(
                  () => _trash
                      ? _controller.restoreTrashed(note)
                      : _controller.restoreArchived(note),
                ),
        ),
        IconButton(
          tooltip: tr('Delete forever'),
          icon: const Icon(TablerIcons.trashX, size: 20),
          onPressed: _busy ? null : () => _deleteForever([note]),
        ),
      ],
    ),
  );
}
