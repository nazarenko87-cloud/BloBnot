part of 'editor_pane.dart';

/// Everything that puts something into the note from a button, a menu, the
/// clipboard or a dropped file — and the exports of the header's menu.
extension _EditorInsert on _EditorPaneState {
  /// Puts [text] in place of the selection. Without a caret (the note is
  /// open for reading) it goes on a line of its own at the end of the note.
  void _insertAtCursor(String text) {
    var insert = text;
    if (!_textController.selection.isValid) {
      if (_after.isNotEmpty) {
        final full = _fullText;
        _showText(full, at: full.length);
      }
      final shown = _textController.text;
      if (shown.isNotEmpty && !shown.endsWith('\n')) insert = '\n$text';
    }
    final old = _textController.text;
    final sel = _textController.selection;
    final start = sel.isValid ? sel.start : old.length;
    final end = sel.isValid ? sel.end : old.length;
    _textController.value = TextEditingValue(
      text: old.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
  }

  Future<void> _export(
    BuildContext context,
    Note note,
    Future<String> Function(Note) exporter,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await exporter(note);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Saved: {path}', {'path': path}))),
      );
    } on Exception catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Export failed: {error}', {'error': e}))),
      );
    }
  }

  /// Copy this note plus every note it wiki-links to as one plain-text block,
  /// ready to paste into any AI chat (v1.3 "Copy AI context").
  Future<void> _copyAiContext(BuildContext context, Note note) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = context.read<VaultController>();
    final buf = StringBuffer('# ${note.title}\n\n$_fullText\n');
    for (final key in note.linkKeys) {
      for (final n in controller.notes) {
        // A secret note stays out of what is pasted elsewhere.
        if (n.titleLower == key && !controller.isSecret(n.title)) {
          buf.write('\n---\n# ${n.title} (linked)\n\n${n.body}\n');
          break;
        }
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    messenger.showSnackBar(
      SnackBar(content: Text(tr('AI context copied to clipboard'))),
    );
  }

  /// Fires when the user has just typed `[[`: opens the note picker so the
  /// link can be completed inline (autocomplete).
  Future<void> _maybeAutocomplete(BuildContext context) async {
    final sel = _textController.selection;
    if (!sel.isValid || !sel.isCollapsed) return;
    final caret = sel.start;
    final text = _textController.text;
    if (caret < 2 || text.substring(caret - 2, caret) != '[[') return;
    // Skip if this `[[` is already closed just ahead.
    if (caret <= text.length - 2 && text.substring(caret, caret + 2) == ']]') {
      return;
    }
    final path = _loadedPath;
    final title = await _chooseNoteTitle(context);
    if (title == null || !mounted || path != _loadedPath) return;
    // `[[` is already typed — insert `title]]` after the caret.
    _insertAtCursor('$title]]');
    _commitText();
  }

  /// Note picker for the link button when nothing is selected: choose a note
  /// and `[[Title]]` is inserted at the cursor.
  Future<void> _pickLink(BuildContext context) async {
    final path = _loadedPath;
    final title = await _chooseNoteTitle(context);
    if (title == null || title.isEmpty) return;
    if (!mounted || path != _loadedPath) return;
    _insertAtCursor('[[$title]]');
    _commitText();
  }

  /// Shared searchable note picker; returns the chosen title or null.
  Future<String?> _chooseNoteTitle(BuildContext context) async {
    final controller = context.read<VaultController>();
    final searchCtrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Link to note')),
        contentPadding: const EdgeInsets.all(12),
        content: StatefulBuilder(
          builder: (context, setDialogState) {
            final q = searchCtrl.text.toLowerCase();
            final matches = controller.notes
                .where(
                  (n) =>
                      n.path != controller.current?.path &&
                      n.titleLower.contains(q),
                )
                .take(10)
                .toList();
            return SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: tr('Search notes…'),
                      prefixIcon: const Icon(Icons.link),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDialogState(() {}),
                    onSubmitted: (_) {
                      if (matches.isNotEmpty) {
                        Navigator.pop(context, matches.first.title);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  for (final n in matches)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.description_outlined, size: 16),
                      title: Text(n.title),
                      onTap: () => Navigator.pop(context, n.title),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Asks for a date and a time and writes them as a `{{remind:}}` tag at the
  /// end of the caret's line.
  Future<void> _insertLineReminder(BuildContext context) async {
    // A line needs a caret: from the reading view go to the editor first.
    if (_mode == ViewMode.preview) _setMode(ViewMode.edit);
    final path = _loadedPath;
    final when = await _askWhen(context, DateTime.now());
    if (when == null || !mounted || path != _loadedPath) return;
    final text = _textController.text;
    final sel = _textController.selection;
    final lineEnd = text.indexOf('\n', sel.isValid ? sel.end : text.length);
    _textController.selection = TextSelection.collapsed(
      offset: lineEnd < 0 ? text.length : lineEnd,
    );
    _insertAtCursor(' ${LineReminders.buildTag(when)}');
    _commitText();
  }

  /// A day and a time from the system's pickers; null when cancelled.
  Future<DateTime?> _askWhen(BuildContext context, DateTime initial) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 5)),
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _editReminder(
    BuildContext context,
    VaultController controller,
    Note note,
    DateTime? existing,
  ) async {
    final when = await _askWhen(context, existing ?? DateTime.now());
    if (when != null) await controller.setReminder(note.title, when);
  }

  Future<void> _pickSticker(BuildContext context) async {
    final path = _loadedPath;
    final asset = await showStickerPicker(context);
    if (asset == null || !mounted || path != _loadedPath) return;
    _insertAtCursor('![sticker]($asset)');
    _commitText();
  }

  Future<void> _attachFile(BuildContext context) async {
    final file = await openFile();
    if (file == null || !context.mounted) return;
    await _attachPaths(context, [file.path]);
  }

  /// Copy one or more files into the vault's attachments and insert links
  /// at the cursor. Shared by the picker button and drag-drop.
  Future<void> _attachPaths(BuildContext context, List<String> paths) async {
    final root = context.read<VaultController>().vaultRoot;
    if (root == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final note = _loadedPath;
    final store = AttachmentStore(root);
    final links = StringBuffer();
    try {
      for (final path in paths) {
        links.write(_linkFor(await store.add(path)));
      }
    } on FileSystemException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr('Could not attach the file: {error}', {'error': e.message}),
          ),
        ),
      );
    }
    if (links.isEmpty || !mounted || note != _loadedPath) return;
    _insertAtCursor(links.toString());
    _commitText();
  }

  static const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp'};

  /// Markdown snippet for an attachment already saved under [name] — an
  /// image embed for picture types, a plain file link otherwise. Shared by
  /// the file picker/drag-drop path and the clipboard-paste path.
  static String _linkFor(String name) {
    final ext = name.contains('.')
        ? name.substring(name.lastIndexOf('.')).toLowerCase()
        : '';
    final target = 'attachments/${AttachmentStore.encodeName(name)}';
    // Square brackets would end the link's text too early.
    final label = name.replaceAll('[', '(').replaceAll(']', ')');
    return _imageExts.contains(ext)
        ? '![$label]($target)\n'
        : '[📎 $label]($target)\n';
  }

  /// Types a `#` on a new line at the end of the note, ready for a tag
  /// name: tags stay part of the note's text.
  void _addTag() {
    final text = _fullText;
    final next = '$text${text.isEmpty || text.endsWith('\n') ? '' : '\n'}#';
    _replaceText(next, caret: next.length);
    _commitText();
    _startWriting(alignment: 0.8);
  }

  /// Opens a new `key: value` line in the note's fields block — creating the
  /// block at the top when there is none — and puts the caret on it.
  void _addField() {
    final text = _fullText;
    final front = parseFrontMatter(text);
    final lines = text.split('\n');
    final int caretLine;
    if (front.hasBlock) {
      caretLine = front.lineCount - 1; // just above the closing fence
      lines.insert(caretLine, '');
    } else {
      lines.insertAll(0, ['---', '', '---']);
      caretLine = 1;
    }
    final caret = lines
        .take(caretLine)
        .fold<int>(0, (sum, l) => sum + l.length + 1);
    _replaceText(lines.join('\n'), caret: caret);
    _commitText();
    _startWriting(alignment: 0.2);
  }

  /// Overrides the TextField's default Ctrl+V: text is pasted as text — a
  /// copy from a spreadsheet or a word processor carries a picture of itself
  /// as well — and an image alone (e.g. a screenshot) is saved into the
  /// vault's attachments and inserted inline, exactly like a dragged-in file.
  Future<void> _handlePaste(BuildContext context) async {
    final root = context.read<VaultController>().vaultRoot;
    final note = _loadedPath;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      text = null; // no text on it, or another program holds the clipboard
    }
    if (text != null && text.trim().isNotEmpty) {
      if (!mounted || note != _loadedPath) return;
      _insertAtCursor(text.replaceAll('\r\n', '\n'));
      _commitText();
      return;
    }
    final image = await Pasteboard.image;
    if (image == null || root == null || !mounted) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final name = await AttachmentStore(
      root,
    ).addBytes('screenshot-$stamp.png', image);
    if (!mounted || note != _loadedPath) return;
    _insertAtCursor(_linkFor(name));
    _commitText();
  }
}
