part of 'editor_pane.dart';

/// "Find in note" and "replace", over the whole note — also one that the
/// editor shows part by part.
extension _EditorFind on _EditorPaneState {
  /// Opens the find bar, or with [replace] its second row too. [text] is what
  /// to look for; without it the selected words are taken.
  void _openFind({String? text, bool replace = false}) {
    if (_hidden || _loadedPath == null) return;
    final reading = _mode == ViewMode.preview;
    if (!_findVisible) _findFromReading = reading;
    final sel = _textController.selection;
    if (text != null) {
      _findController.text = text;
    } else if (!reading && sel.isValid && !sel.isCollapsed) {
      final selected = sel.textInside(_textController.text);
      if (selected.length <= 100 && !selected.contains('\n')) {
        _findController.text = selected;
      }
    }
    // Matches are marked in the editor, so reading turns to it for a while.
    if (reading) _setMode(ViewMode.edit, focus: false);
    _update(() {
      _findVisible = true;
      _replaceVisible = replace;
    });
    _findController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _findController.text.length,
    );
    _findFocus.requestFocus();
    _search(jump: true);
  }

  void _closeFind() {
    final back = _findFromReading && _mode == ViewMode.edit;
    _matches = const [];
    _textController.showMatches(const [], -1);
    _update(() => _findVisible = false);
    if (back) {
      _setMode(ViewMode.preview);
    } else {
      _focus.requestFocus();
    }
  }

  /// Looks the text up again; with [jump] goes to the first match from the
  /// caret on.
  void _search({bool jump = false}) {
    final wanted = _findController.text;
    _matches = wanted.isEmpty
        ? const []
        : [for (final m in _findPattern(wanted).allMatches(_fullText)) m.start];
    if (jump) {
      final from = _caret;
      final next = _matches.indexWhere((m) => m >= from);
      _match = next < 0 ? 0 : next;
    } else {
      _match = _match.clamp(0, math.max(0, _matches.length - 1));
    }
    _update(() {});
    if (jump && _matches.isNotEmpty) {
      _goToMatch();
    } else {
      _markMatches();
    }
  }

  static RegExp _findPattern(String wanted) =>
      RegExp(RegExp.escape(wanted), caseSensitive: false);

  void _stepMatch(int step) {
    if (_matches.isEmpty) return;
    _update(() => _match = (_match + step) % _matches.length);
    _goToMatch();
  }

  void _goToMatch() {
    _caretTo(
      _matches[_match],
      length: _findController.text.length,
      focus: false,
    );
    _markMatches();
  }

  /// Hands the matches inside the shown part to the highlighter.
  void _markMatches() {
    final start = _before.length;
    final end = start + _textController.text.length;
    final length = _findController.text.length;
    final shown = <TextRange>[];
    var current = -1;
    for (final (i, m) in _matches.indexed) {
      if (m < start) continue;
      if (m + length > end) break;
      if (i == _match) current = shown.length;
      shown.add(TextRange(start: m - start, end: m - start + length));
    }
    _textController.showMatches(shown, current);
  }

  void _replaceOne() {
    if (_matches.isEmpty) return;
    final at = _matches[_match];
    final by = _replaceController.text;
    _replaceText(
      _fullText.replaceRange(at, at + _findController.text.length, by),
      caret: at + by.length,
    );
    _commitText();
    _search(jump: true);
  }

  void _replaceAll(BuildContext context) {
    final wanted = _findController.text;
    if (wanted.isEmpty) return;
    final count = _matches.length;
    if (count > 0) {
      final by = _replaceController.text;
      _setBody(_fullText.replaceAllMapped(_findPattern(wanted), (_) => by));
      _search();
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('Replaced: {n}', {'n': count}))));
  }

  Widget _findBar(BuildContext context) {
    InputDecoration box(String hint) => InputDecoration(
      hintText: hint,
      isDense: true,
      border: const OutlineInputBorder(),
    );
    final wanted = _findController.text;
    final count = _matches.isEmpty
        ? (wanted.isEmpty ? '' : tr('Not found'))
        : '${_match + 1} / ${_matches.length}';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _closeFind,
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
            _stepMatch(-1),
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('find-field'),
                    controller: _findController,
                    focusNode: _findFocus,
                    decoration: box(tr('Find in note')).copyWith(
                      suffix: Text(
                        count,
                        key: const Key('find-count'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    onChanged: (_) => _search(jump: true),
                    // Enter: the next match, and the field keeps the focus.
                    onEditingComplete: () => _stepMatch(1),
                  ),
                ),
                IconButton(
                  tooltip: tr('Previous (Shift+F3)'),
                  icon: const Icon(TablerIcons.chevronUp, size: 20),
                  onPressed: () => _stepMatch(-1),
                ),
                IconButton(
                  tooltip: tr('Next (F3)'),
                  icon: const Icon(TablerIcons.chevronDown, size: 20),
                  onPressed: () => _stepMatch(1),
                ),
                IconButton(
                  tooltip: tr('Replace (Ctrl+H)'),
                  isSelected: _replaceVisible,
                  icon: const Icon(TablerIcons.replace, size: 18),
                  onPressed: () =>
                      _update(() => _replaceVisible = !_replaceVisible),
                ),
                IconButton(
                  tooltip: tr('Close (Esc)'),
                  icon: const Icon(TablerIcons.x, size: 18),
                  onPressed: _closeFind,
                ),
              ],
            ),
            if (_replaceVisible)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('replace-field'),
                        controller: _replaceController,
                        decoration: box(tr('Replace with')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _replaceOne,
                      child: Text(tr('Replace')),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () => _replaceAll(context),
                      child: Text(tr('Replace all')),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Over the text of a long note: which part is being edited, the list of
/// parts by their headings, and the way to the next one.
class _PartBar extends StatelessWidget {
  const _PartBar({
    required this.parts,
    required this.index,
    required this.onOpen,
  });

  final List<NoteSection> parts;
  final int index;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.62);
    final style = TextStyle(fontSize: 12.5, color: muted);
    Widget arrow(IconData icon, String tip, int to) => IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 18),
      onPressed: to < 0 || to >= parts.length ? null : () => onOpen(to),
    );
    return Padding(
      key: const Key('part-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: [
          arrow(TablerIcons.chevronLeft, tr('Previous part'), index - 1),
          Flexible(
            child: PopupMenuButton<int>(
              key: const Key('part-menu'),
              tooltip: tr(
                'A long note is edited part by part, so typing stays quick. '
                'The file holds all of it.',
              ),
              initialValue: index,
              onSelected: onOpen,
              itemBuilder: (context) => [
                for (final (i, p) in parts.indexed)
                  PopupMenuItem(
                    value: i,
                    height: 36,
                    child: Text(
                      '${i + 1}.  ${p.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Part {n} of {all}', {
                        'n': index + 1,
                        'all': parts.length,
                      }),
                      style: style.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Flexible(
                      child: Text(
                        '  ·  ${parts[index].title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    Icon(TablerIcons.chevronDown, size: 16, color: muted),
                  ],
                ),
              ),
            ),
          ),
          arrow(TablerIcons.chevronRight, tr('Next part'), index + 1),
        ],
      ),
    );
  }
}
