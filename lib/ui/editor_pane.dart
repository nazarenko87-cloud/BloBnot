import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:pasteboard/pasteboard.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../services/attachment_store.dart';
import '../services/export_service.dart';
import '../services/open_external.dart';
import '../services/settings_store.dart';
import '../state/vault_controller.dart';
import '../utils/editor_ops.dart';
import '../utils/line_reminders.dart';
import '../utils/markdown_highlight.dart';
import '../utils/note_sections.dart';
import '../utils/preview_links.dart';
import '../utils/properties.dart';
import '../utils/shown_text.dart';
import 'focus_mode.dart';
import 'folder_picker.dart';
import 'note_dialogs.dart';
import 'note_list.dart' show noteStampLabel;
import 'preview_blocks.dart';
import 'preview_selection.dart';
import 'preview_tables.dart';
import 'sticker_picker.dart';
import 'theme.dart';

part 'editor_find.dart';
part 'editor_insert.dart';
part 'editor_line_numbers.dart';
part 'editor_panels.dart';
part 'editor_phone_bar.dart';
part 'editor_preview.dart';
part 'editor_toolbar.dart';

enum ViewMode { edit, split, preview }

/// What the window can ask of the open note's editor (its shortcuts work
/// wherever the keyboard focus is).
abstract interface class EditorCommands {
  /// Opens "Find in note", looking for [text] when given.
  void find({String? text, bool replace = false});

  /// From reading to writing and back, at the same place.
  void toggleReading();
}

class EditorPane extends StatefulWidget {
  const EditorPane({super.key, this.asPage = false});

  /// Fills a phone's screen by itself: one app bar with a back arrow in place
  /// of the header.
  final bool asPage;

  @override
  State<EditorPane> createState() => _EditorPaneState();
}

/// A note longer than this is put in the editor a frame after it is chosen
/// (see [_EditorPaneState._syncFrom]).
const int _kDeferLoadAbove = 100000;

/// Characters above which the editor's text is not handed to the system's
/// accessibility tree (see [_EditorPaneState._editor]).
const int _kSemanticsLimit = 50000;

class _EditorPaneState extends State<EditorPane> implements EditorCommands {
  final _textController = HighlightingTextController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  final _previewScroll = ScrollController();

  /// A new one for every text put in the editor, so the undo steps of one
  /// note can never be applied to another.
  GlobalKey _fieldKey = GlobalKey();

  /// Keeps the scroll place when the preview opens beside the text.
  final _writingKey = GlobalKey();
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  final _findFocus = FocusNode();
  ViewMode _mode = ViewMode.edit;
  String? _loadedPath;

  /// A long note's text is on its way into the editor (one frame).
  bool _loading = false;

  /// The secret note whose text was asked for; any other secret note opens
  /// hidden again.
  String? _revealed;
  bool _findVisible = false;
  bool _replaceVisible = false;

  /// The find bar was opened while reading: closing it goes back there.
  bool _findFromReading = false;

  /// Where the looked-up text is in the note, and which place is shown.
  List<int> _matches = const [];
  int _match = 0;

  /// A long note is edited part by part (see note_sections.dart): the parts,
  /// the one in the text field, and the text around it. All empty for a note
  /// that is shown whole.
  List<NoteSection> _parts = const [];
  int _part = 0;
  String _before = '';
  String _after = '';
  int _linesBefore = 0;

  /// The whole text of the note as edited here.
  String get _fullText => _before.isEmpty && _after.isEmpty
      ? _textController.text
      : '$_before${_textController.text}$_after';

  /// Where the caret is in the whole text.
  int get _caret {
    final sel = _textController.selection;
    return _before.length + (sel.isValid ? sel.start : 0);
  }

  /// Body shown in the preview pane, refreshed on a 200ms debounce so the
  /// Markdown tree is not re-parsed on every keystroke.
  String _previewBody = '';
  Timer? _previewTimer;

  /// Joins a copied preview selection with line breaks and tabs.
  final _previewSelection = ReadingOrderSelectionDelegate();
  _PreviewText? _previewText;
  Object? _previewKey;
  Widget? _previewWidget;

  /// Clicks in the preview, for telling a double click.
  PointerDownEvent? _lastPress;
  bool _doublePress = false;
  DateTime _linkTapped = DateTime(0);

  bool _dropActive = false;
  StreamSubscription<String>? _inserts;

  @override
  void initState() {
    super.initState();
    // Live preview reveals the Markdown marks only on the caret's line, and
    // only while the editor has focus.
    _focus.addListener(() => _textController.editing = _focus.hasFocus);
    _textController.live = context.read<VaultController>().settings.livePreview;
    _inserts = context.read<VaultController>().insertRequests.listen((text) {
      if (!mounted) return;
      _insertAtCursor(text);
      _commitText();
    });
  }

  @override
  void dispose() {
    _inserts?.cancel();
    _previewTimer?.cancel();
    _previewSelection.dispose();
    _textController.dispose();
    _scroll.dispose();
    _previewScroll.dispose();
    _focus.dispose();
    _findFocus.dispose();
    _findController.dispose();
    _replaceController.dispose();
    super.dispose();
  }

  /// [setState] for the part files.
  void _update(VoidCallback change) => setState(change);

  /// Sends the text to be saved. A dialog may outlive the note it was opened
  /// for; the text of one note must never reach another.
  void _commitText() {
    final controller = context.read<VaultController>();
    if (controller.current?.path != _loadedPath) return;
    controller.editCurrentBody(_fullText);
    _schedulePreview();
  }

  void _schedulePreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      if (_findVisible) _search();
      // Nothing to draw while only the editor is on screen; the preview
      // takes the text when it is opened.
      if (_mode == ViewMode.edit) return;
      final body = _fullText;
      if (_previewBody != body) setState(() => _previewBody = body);
    });
  }

  /// Keep the caret's line inside the visible viewport of the outer
  /// [_scroll] view. The `TextField` here is unbounded (`expands: false`
  /// inside a `SingleChildScrollView`) so it never scrolls itself as the
  /// note grows — without this, typing past the bottom of a small window
  /// wrote new lines the toolbar/panels below the editor were covering.
  void _ensureCaretVisible(double scale) {
    if (!_scroll.hasClients) return;
    final sel = _textController.selection;
    final editable = _editable();
    if (!sel.isValid || editable == null) return;
    final caret = editable.getLocalRectForCaret(
      TextPosition(
        offset: sel.baseOffset.clamp(0, _textController.text.length),
      ),
    );
    // The editable starts below the gap at the top of the scrolled content.
    final caretTop = caret.top + _editorTopGap;
    final caretBottom = caret.bottom + _editorTopGap;
    final position = _scroll.position;
    final viewTop = position.pixels;
    final viewBottom = viewTop + position.viewportDimension;
    const margin = 8.0;
    if (caretBottom + margin > viewBottom) {
      _scroll.animateTo(
        (caretBottom + margin - position.viewportDimension).clamp(
          0,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
      );
    } else if (caretTop - margin < viewTop) {
      _scroll.animateTo(
        (caretTop - margin).clamp(0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
      );
    }
  }

  /// The laid-out text of the editor, for caret and line positions.
  RenderEditable? _editable() {
    final root = _fieldKey.currentContext?.findRenderObject();
    if (root == null) return null;
    RenderEditable? found;
    void visit(RenderObject node) {
      if (found != null) return;
      if (node is RenderEditable) {
        found = node;
        return;
      }
      node.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  /// Puts [full] in the editor: all of it, or, when it is long, the part of
  /// it around [at]. The scroll place and the undo steps are kept when it is
  /// the part shown already, unless the note is a [fresh] one.
  void _showText(String full, {int at = 0, bool fresh = false}) {
    final parts = full.length > kSectionAbove
        ? splitSections(full)
        : const <NoteSection>[];
    final whole = parts.length < 2;
    _parts = whole ? const [] : parts;
    _part = whole ? 0 : sectionAt(parts, at);
    final start = whole ? 0 : parts[_part].start;
    final end = whole ? full.length : parts[_part].end;
    final same = !fresh && start == _before.length;
    _before = full.substring(0, start);
    _after = full.substring(end);
    _linesBefore = '\n'.allMatches(_before).length;
    if (!same) {
      _fieldKey = GlobalKey();
      if (_scroll.hasClients) _scroll.position.correctPixels(0);
    }
    _textController.startsNote = start == 0;
    _textController.value = TextEditingValue(text: full.substring(start, end));
  }

  /// Puts an edited version of the same note in, with the caret at [caret].
  void _replaceText(String full, {required int caret}) {
    final at = caret.clamp(0, full.length);
    _showText(full, at: at);
    _textController.selection = TextSelection.collapsed(
      offset: (at - _before.length).clamp(0, _textController.text.length),
    );
  }

  /// Replace the whole body from outside the TextField (checkbox toggles,
  /// find&replace) and persist.
  void _setBody(String body) {
    _replaceText(body, caret: _caret);
    setState(() => _previewBody = body); // immediate — discrete edits
    _commitText();
  }

  /// Puts the caret at [offset] of the whole note, [length] characters of it
  /// selected, turning to that part of a long note, and scrolls there.
  void _caretTo(
    int offset, {
    int length = 0,
    double alignment = 0.3,
    bool focus = true,
  }) {
    final full = _fullText;
    final at = offset.clamp(0, full.length);
    final end = _before.length + _textController.text.length;
    if (at < _before.length || (at >= end && _after.isNotEmpty)) {
      _showText(full, at: at);
    }
    final size = _textController.text.length;
    final local = at - _before.length;
    _textController.selection = TextSelection(
      baseOffset: local.clamp(0, size),
      extentOffset: (local + length).clamp(0, size),
    );
    setState(() {});
    if (focus) _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(alignment));
  }

  /// Scrolls the editor so that the caret's line is [alignment] of the way
  /// down the visible part.
  void _reveal(double alignment) {
    final editable = mounted ? _editable() : null;
    if (editable == null || !editable.hasSize || !_scroll.hasClients) return;
    final sel = _textController.selection;
    final caret = editable.getLocalRectForCaret(
      TextPosition(offset: math.max(0, sel.start)),
    );
    final position = _scroll.position;
    _scroll.jumpTo(
      (caret.top + _editorTopGap - position.viewportDimension * alignment)
          .clamp(0, position.maxScrollExtent),
    );
  }

  /// Goes to the editor, where the caret is.
  void _startWriting({double alignment = 0.3}) {
    if (_mode == ViewMode.preview) _mode = ViewMode.edit;
    _caretTo(_caret, alignment: alignment);
  }

  /// Switches between reading, writing and both, staying at the same place of
  /// the text — or going to [at].
  void _setMode(ViewMode mode, {int? at, bool focus = true}) {
    if (mode == _mode) return;
    if (_mode == ViewMode.preview) {
      final place = at ?? _readingOffset();
      setState(() => _mode = mode);
      // An exact place gets the caret there; a rough one its line's start.
      final line = place == 0 ? 0 : _fullText.lastIndexOf('\n', place - 1) + 1;
      _caretTo(at ?? line, alignment: at == null ? 0.02 : 0.35, focus: focus);
      return;
    }
    final length = _fullText.length;
    final place = _writingOffset();
    setState(() {
      _mode = mode;
      _previewBody = _fullText;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_previewScroll.hasClients || length == 0) return;
      final position = _previewScroll.position;
      _previewScroll.jumpTo(position.maxScrollExtent * place / length);
    });
  }

  /// Where in the whole text the top line of the editor is.
  int _writingOffset() {
    final editable = _editable();
    if (editable == null || !editable.hasSize || !_scroll.hasClients) return 0;
    final y = _scroll.position.pixels;
    if (y <= 1) return _before.length;
    return _before.length +
        editable
            .getPositionForPoint(
              // The view's top edge, in the field's own coordinates.
              editable.localToGlobal(
                Offset(0, math.max(0, y - _editorTopGap) + 4),
              ),
            )
            .offset;
  }

  @override
  void toggleReading() {
    if (_loadedPath == null || _hidden) return;
    _setMode(_mode == ViewMode.preview ? ViewMode.edit : ViewMode.preview);
  }

  @override
  void find({String? text, bool replace = false}) =>
      _openFind(text: text, replace: replace);

  /// The note is secret and its text was not asked for.
  bool get _hidden {
    final controller = context.read<VaultController>();
    final note = controller.current;
    return note != null &&
        controller.isSecret(note.title) &&
        _revealed != note.path;
  }

  int _loadedReload = 0;

  /// A note also changed on another device: say where the other version
  /// went, once, after this frame.
  void _showConflictNotice(VaultController controller) {
    final notice = controller.conflictNotice;
    if (notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || controller.conflictNotice != notice) return;
      controller.clearConflictNotice();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 8)),
      );
    });
  }

  /// Sync the text field when the selected note changes (but not on our own
  /// edits, which would move the cursor) — or when the vault was re-read and
  /// the file may hold a newer copy from another device. A reload writes any
  /// pending edit first, so taking the file's text then loses nothing.
  void _syncFrom(Note? note, int reloadCount, {bool dirty = false}) {
    if (note == null) {
      _textController.clear();
      _loadedPath = null;
      _previewBody = '';
      return;
    }
    if (note.path != _loadedPath) {
      final controller = context.read<VaultController>();
      final created = note.path == controller.createdPath;
      final big = note.body.length > _kDeferLoadAbove && _loadedPath != null;
      _loadedPath = note.path;
      _loadedReload = reloadCount;
      // A note opens for reading (unless settings say otherwise); a new or a
      // blank one opens for writing.
      _mode = controller.settings.openForReading && !created && !_isBlank(note)
          ? ViewMode.preview
          : ViewMode.edit;
      // Leaving a secret note hides it again.
      _revealed = null;
      _findVisible = false;
      _matches = const [];
      _textController.showMatches(const [], -1);
      _showText(note.body, fresh: true);
      _previewBody = note.body;
      if (_previewScroll.hasClients) _previewScroll.position.correctPixels(0);
      // Laying a very long note out takes a moment of its own. The new note
      // is shown at once, with a spinner for the text, and the text follows
      // in the next frame — the click is answered, not waited for.
      _loading = big;
      if (big || created) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _loadedPath != note.path) return;
          if (_loading) setState(() => _loading = false);
          if (created) _caretTo(_fullText.length, alignment: 0.6);
        });
      }
    } else if (reloadCount != _loadedReload && !dirty) {
      // While an edit is buffered the editor holds the newer text (typed
      // during the reload); its pending save will write it out.
      _loadedReload = reloadCount;
      if (_fullText != note.body) {
        final had = _textController.selection.isValid;
        final caret = _caret;
        if (had) {
          _replaceText(note.body, caret: caret);
        } else {
          _showText(note.body, at: _before.length);
        }
        _previewBody = note.body;
      }
    }
  }

  /// Nothing in the note yet but its own title.
  static bool _isBlank(Note note) {
    final text = stripFrontMatter(note.body).trim();
    return text.isEmpty || text == '# ${note.title}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    final note = controller.current;
    _syncFrom(note, controller.reloadCount, dirty: controller.isDirty);
    _showConflictNotice(controller);

    if (note == null) {
      return Center(child: Text(tr('No note selected')));
    }

    return CallbackShortcuts(
      bindings: {
        // Not while reading: there is no caret to see the change at.
        if (_mode != ViewMode.preview) ...{
          const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
              _wrap('**', '**'),
          const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
              _wrap('*', '*'),
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              _wrap('[[', ']]'),
        },
        const SingleActivator(LogicalKeyboardKey.keyE, control: true):
            toggleReading,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): find,
        const SingleActivator(LogicalKeyboardKey.keyH, control: true): () =>
            find(replace: true),
        if (_findVisible) ...{
          const SingleActivator(LogicalKeyboardKey.f3): () => _stepMatch(1),
          const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
              _stepMatch(-1),
          const SingleActivator(LogicalKeyboardKey.escape): _closeFind,
        },
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: () {
          final toolbar = _Toolbar(
            controller: _textController,
            onChanged: _commitText,
            onAttach: () => _attachFile(context),
            onSticker: () => _pickSticker(context),
            onAddField: _addField,
            onLinkPicker: () => _pickLink(context),
          );
          final body = Expanded(
            // Found again when the bars around it come and go.
            key: const ValueKey('note-body'),
            child: DropTarget(
              onDragDone: (detail) => _attachPaths(
                context,
                detail.files.map((f) => f.path).toList(),
              ),
              onDragEntered: (_) => setState(() => _dropActive = true),
              onDragExited: (_) => setState(() => _dropActive = false),
              child: Stack(
                children: [
                  Positioned.fill(child: _body(context, note)),
                  if (_dropActive)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Container(
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.12),
                          alignment: Alignment.center,
                          child: Text(
                            tr('Drop files to attach'),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
          // Focus mode keeps the text and its header; panels and the toolbar
          // go (the shortcuts — Ctrl+B, Ctrl+I, Ctrl+K — still work).
          final focus = FocusModeScope.maybeOf(context)?.active ?? false;
          final rest = [
            if (_findVisible) _findBar(context),
            const Divider(height: 1),
            body,
            if (!focus && MediaQuery.sizeOf(context).width >= kMobileBreakpoint)
              _NoteFooter(note: note, onAddTag: _addTag),
            if (!focus) ...[
              _BacklinksPanel(note: note),
              _AttachmentsPanel(
                note: note,
                onAttach: () => _attachFile(context),
                onDeleted: (name) =>
                    _setBody(AttachmentStore.stripLink(_fullText, name)),
              ),
            ],
          ];
          // Thumb-reachable: on a phone the formatting toolbar sits at the
          // bottom instead of just under the header.
          final isMobile = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
          // Formatting buttons only where there is something to format.
          final writing = _mode != ViewMode.preview;
          return [
            if (widget.asPage)
              _phoneBar(context, controller, note)
            else
              _header(context, controller, note),
            if (writing && !isMobile && !focus) toolbar,
            ...rest,
            if (writing && isMobile) toolbar,
          ];
        }(),
      ),
    );
  }

  void _wrap(String left, String right) {
    EditorOps.wrapSelection(_textController, left, right);
    _commitText();
  }

  // Reminder bell and Edit/Split/Preview: 15% over Material's 24 and 18.
  /// Keeps the first line, often a large heading, off the toolbar above it.
  static const double _editorTopGap = 14;
  static const double _headerIconSize = 27.6;
  static const double _modeIconSize = 20.7;

  /// Below this header width the word count and status icons are dropped.
  static const double _metaMinWidth = 400;

  /// Above this window width the save state is named, not only an icon.
  static const double _statusWordsMinWidth = 1100;

  Widget _header(BuildContext context, VaultController controller, Note note) {
    final reminder = controller.reminderFor(note.title);
    // On mobile the note title already sits in the AppBar — showing it again
    // here would just duplicate it and burn scarce vertical space.
    final isMobile = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
    final shell = Theme.of(context).extension<ShellStyle>();
    final focus = FocusModeScope.maybeOf(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // One line: title, then the small facts after it. The file path used to
    // take a line of its own; it is in the copy button's tooltip now.
    // The word count lives in the footer under the text on the desktop.
    final folder = controller.projectOf(note);
    final meta = [
      if (isMobile)
        Flexible(
          child: Text(
            '${tr('{n} words · {m} min', {'n': note.wordCount, 'm': note.readMinutes})}'
            '${reminder != null ? '  ·  🔔 ${_fmt(reminder)}' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ),
      // Save indicator (icon-only; label in the tooltip).
      _SaveStatus(
        status: controller.saveStatus,
        words: MediaQuery.sizeOf(context).width >= _statusWordsMinWidth,
      ),
      // Copyable file path (v1.3): click puts it on the clipboard.
      Tooltip(
        message:
            '${_breadcrumb(controller.vaultRoot, note.path)}\n'
            '${tr('Click to copy the file path')}',
        child: InkWell(
          key: const Key('copy-note-path'),
          borderRadius: BorderRadius.circular(4),
          onTap: () => _copyPath(context, note),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(Icons.copy, size: 12, color: muted),
          ),
        ),
      ),
    ];
    // The focus button only where the header has room for it.
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
        child: Row(
          children: [
            // Title and facts share what the buttons leave; both shorten
            // with an ellipsis rather than push the buttons off the card. A
            // very narrow card keeps the title alone.
            Expanded(
              child: Row(
                children: [
                  if (!isMobile && folder.isNotEmpty && box.maxWidth >= 560)
                    Flexible(
                      child: Text(
                        '$folder  ›  ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: muted),
                      ),
                    ),
                  if (!isMobile)
                    Flexible(
                      flex: 3,
                      child: Tooltip(
                        message: note.title,
                        waitDuration: const Duration(milliseconds: 700),
                        child: Text(
                          note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            fontFamily: shell?.serifTitles ?? false
                                ? 'Georgia'
                                : null,
                            fontFamilyFallback: shell?.serifTitles ?? false
                                ? kMastheadFontFallback
                                : null,
                          ),
                        ),
                      ),
                    ),
                  if (isMobile || box.maxWidth >= _metaMinWidth) ...[
                    if (!isMobile) const SizedBox(width: 12),
                    for (final m in meta) ...[m, const SizedBox(width: 6)],
                  ],
                ],
              ),
            ),
            if (!isMobile && box.maxWidth >= 620)
              IconButton(
                key: const Key('header-pin'),
                tooltip: controller.isPinned(note.title)
                    ? tr('Unpin')
                    : tr('Pin to top'),
                icon: Icon(
                  controller.isPinned(note.title)
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                  size: 20,
                  color: controller.isPinned(note.title)
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                onPressed: () => controller.togglePin(note.title),
              ),
            if (focus != null && (focus.active || box.maxWidth >= 560))
              IconButton(
                key: const Key('focus-toggle'),
                tooltip: focus.active
                    ? tr('Leave focus mode (Esc)')
                    : tr('Focus mode (Ctrl+.)'),
                icon: Icon(
                  focus.active ? Icons.close_fullscreen : Icons.open_in_full,
                  size: 20,
                ),
                onPressed: focus.toggle,
              ),
            _reminderMenu(context, controller, note, iconSize: _headerIconSize),
            PopupMenuButton<String>(
              key: const Key('note-menu'),
              tooltip: tr('Find, export'),
              icon: const Icon(Icons.more_vert, size: 21),
              onSelected: (v) => switch (v) {
                'find' => _openFind(),
                'move' => moveNoteWithDialog(context, note),
                'html' => _export(context, note, ExportService.toHtml),
                'pdf' => _export(context, note, ExportService.toPdf),
                'ai' => _copyAiContext(context, note),
                _ => null,
              },
              itemBuilder: (context) => [
                _menuItem(
                  'find',
                  Icons.search,
                  tr('Find in note'),
                  shortcut: isMobile ? null : 'Ctrl+F',
                ),
                _menuItem(
                  'move',
                  Icons.drive_file_move_outlined,
                  tr('Move to folder…'),
                ),
                _menuItem('html', Icons.code, tr('Export HTML')),
                _menuItem(
                  'pdf',
                  Icons.picture_as_pdf_outlined,
                  tr('Export PDF'),
                ),
                _menuItem(
                  'ai',
                  Icons.smart_toy_outlined,
                  tr('Copy AI context'),
                ),
              ],
            ),
            // Bounded so the FittedBox actually scales it down on narrow cards.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 152),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: SegmentedButton<ViewMode>(
                  // Side by side has no room on a phone.
                  segments: [
                    ButtonSegment(
                      value: ViewMode.edit,
                      icon: const Icon(Icons.edit),
                      tooltip: tr('Edit (Ctrl+E)'),
                    ),
                    if (!isMobile)
                      ButtonSegment(
                        value: ViewMode.split,
                        icon: const Icon(Icons.vertical_split),
                        tooltip: tr('Edit and preview side by side'),
                      ),
                    ButtonSegment(
                      value: ViewMode.preview,
                      icon: const Icon(Icons.visibility),
                      tooltip: tr('Read (Ctrl+E)'),
                    ),
                  ],
                  selected: {
                    isMobile && _mode == ViewMode.split ? ViewMode.edit : _mode,
                  },
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    iconSize: WidgetStatePropertyAll(_modeIconSize),
                    minimumSize: WidgetStatePropertyAll(Size(0, 46)),
                  ),
                  onSelectionChanged: (s) => _setMode(s.first),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reminderMenu(
    BuildContext context,
    VaultController controller,
    Note note, {
    required double iconSize,
  }) {
    final reminder = controller.reminderFor(note.title);
    return PopupMenuButton<String>(
      tooltip: tr('Reminders'),
      iconSize: iconSize,
      icon: Icon(
        reminder == null
            ? Icons.notifications_none
            : Icons.notifications_active,
        color: reminder == null ? null : Theme.of(context).colorScheme.primary,
      ),
      onSelected: (v) => switch (v) {
        'note' => _editReminder(context, controller, note, reminder),
        'line' => _insertLineReminder(context),
        'remove' => controller.clearReminder(note.title),
        _ => null,
      },
      itemBuilder: (context) => [
        _menuItem(
          'note',
          Icons.sticky_note_2_outlined,
          reminder == null
              ? tr('Reminder on note')
              : tr('Change the reminder ({when})', {'when': _fmt(reminder)}),
        ),
        if (reminder != null)
          _menuItem(
            'remove',
            Icons.notifications_off_outlined,
            tr('Remove the reminder'),
          ),
        _menuItem('line', Icons.alarm_add, tr('Reminder on line (at cursor)')),
      ],
    );
  }

  static PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    String? shortcut,
  }) => PopupMenuItem(
    value: value,
    child: ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 18),
      title: Text(label),
      trailing: shortcut == null
          ? null
          : Text(shortcut, style: TextStyle(color: Colors.grey.shade500)),
    ),
  );

  /// Breadcrumb like "Vault / Project / Note.md" from an absolute path.
  static String _breadcrumb(String? vaultRoot, String path) {
    if (vaultRoot == null || !path.startsWith(vaultRoot)) return path;
    final rel = path
        .substring(vaultRoot.length)
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    final vaultName = vaultRoot
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .last;
    return [vaultName, ...rel].join('  /  ');
  }

  static String _fmt(DateTime t) =>
      '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Widget _body(BuildContext context, Note note) {
    final secret = context.select<VaultController, bool>(
      (c) => c.isSecret(note.title),
    );
    if (secret && _revealed != note.path) {
      return _SecretCover(onShow: () => setState(() => _revealed = note.path));
    }
    if (_loading) {
      return const Center(
        key: Key('note-loading'),
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    final phone = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
    final mode = phone && _mode == ViewMode.split ? ViewMode.edit : _mode;
    return switch (mode) {
      ViewMode.edit => _editor(context),
      ViewMode.preview => _preview(),
      ViewMode.split => Row(
        children: [
          Expanded(child: _editor(context)),
          const VerticalDivider(width: 1),
          Expanded(child: _preview()),
        ],
      ),
    };
  }

  Widget _editor(BuildContext context) {
    final settings = context.select<VaultController, VaultSettings>(
      (c) => c.settings,
    );
    final scale = settings.editorScale;
    if (_textController.live != settings.livePreview) {
      // Not during build: the setter notifies the text field.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _textController.live = settings.livePreview,
      );
    }
    final field = Scrollbar(
      key: _writingKey,
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        // Bottom padding keeps the last line clear of whatever sits right
        // below the editor (attachments/backlinks panels, or the toolbar on
        // a narrow/mobile window) instead of the caret writing flush against
        // the very edge of the visible area.
        padding: const EdgeInsets.only(top: _editorTopGap, bottom: 32),
        child: _readable(
          settings,
          // No IntrinsicHeight here: it laid the whole text out a second
          // time on every keystroke. The line numbers size themselves from
          // the editor's own layout instead.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (settings.lineNumbers)
                _LineNumbers(
                  text: _textController,
                  scale: scale,
                  editable: _editable,
                  scroll: _scroll,
                  before: _linesBefore,
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Actions(
                    // Overrides the TextField's built-in Ctrl+V — an image
                    // on the clipboard is saved as an attachment instead of
                    // being silently ignored/pasted as nothing.
                    actions: <Type, Action<Intent>>{
                      PasteTextIntent: CallbackAction<PasteTextIntent>(
                        onInvoke: (intent) {
                          _handlePaste(context);
                          return null;
                        },
                      ),
                    },
                    // A long note's text is kept from the system's
                    // accessibility tree: Windows reads it back whole after
                    // every change, which took seconds on a note of a few
                    // hundred thousand characters (6.8 s at 430 000).
                    // Decided from the field's own text, which is filled in
                    // after this builds: a check here alone missed the note
                    // being opened. The field itself is not rebuilt.
                    child: ListenableBuilder(
                      listenable: _textController,
                      builder: (context, field) => ExcludeSemantics(
                        excluding:
                            _textController.text.length > _kSemanticsLimit,
                        child: field,
                      ),
                      child: TextField(
                        key: _fieldKey,
                        controller: _textController,
                        focusNode: _focus,
                        // Whole-row selection boxes: they also give the line
                        // numbers each row's true height.
                        selectionHeightStyle: BoxHeightStyle.max,
                        maxLines: null,
                        expands: false,
                        keyboardType: TextInputType.multiline,
                        // Proportional for reading; code keeps its own
                        // monospace (see the highlighter).
                        style: TextStyle(height: 1.55, fontSize: 15.5 * scale),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isCollapsed: true,
                        ),
                        // Right-click menu gains "Reminder on line…".
                        contextMenuBuilder: (context, editableTextState) =>
                            AdaptiveTextSelectionToolbar.buttonItems(
                              anchors: editableTextState.contextMenuAnchors,
                              buttonItems: [
                                ...editableTextState.contextMenuButtonItems,
                                ContextMenuButtonItem(
                                  label: tr('Reminder on line…'),
                                  onPressed: () {
                                    ContextMenuController.removeAny();
                                    _insertLineReminder(context);
                                  },
                                ),
                              ],
                            ),
                        onChanged: (_) {
                          _commitText();
                          _maybeAutocomplete(context);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _ensureCaretVisible(scale),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (_parts.isEmpty) return field;
    return Column(
      children: [
        _PartBar(
          parts: _parts,
          index: _part,
          onOpen: (i) => _caretTo(_partStart(i), alignment: 0),
        ),
        Expanded(child: field),
      ],
    );
  }

  /// Where part [i] begins now: the parts after the shown one have moved by
  /// what was typed since the note was split.
  int _partStart(int i) {
    final typed =
        _before.length + _textController.text.length - _parts[_part].end;
    return _parts[i].start + (i > _part ? typed : 0);
  }

  /// At most about 100 characters per line, centred, when the window is
  /// wider than that and the setting is on.
  Widget _readable(VaultSettings settings, Widget child) {
    if (!settings.readableWidth) return child;
    // Average glyph width is about 0.6 em; plus line numbers and padding.
    final maxWidth = 100 * 14 * settings.editorScale * 0.6 + 80;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
