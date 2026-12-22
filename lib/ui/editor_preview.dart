part of 'editor_pane.dart';

/// A note's text made ready for the preview: worked out once per text, not on
/// every rebuild of the window.
class _PreviewText {
  factory _PreviewText(String source) {
    // The fields block is shown as a card above the text, not as raw lines.
    // Linkify keeps line counts, so dropping the block's lines from the
    // rendered text leaves checkbox line numbers pointing at `source`.
    final front = parseFrontMatter(source);
    final linked = linkifyPreview(source);
    final rendered = front.hasBlock
        ? linked.split('\n').skip(front.lineCount).join('\n')
        : linked;
    return _PreviewText._(
      source,
      front,
      rendered.length <= kWholePreviewLimit
          ? [rendered]
          : splitMarkdownForPreview(rendered),
    );
  }

  _PreviewText._(this.source, this.front, this.pieces);

  final String source;
  final FrontMatter front;

  /// One piece, or several of a very long note.
  final List<String> pieces;
}

extension _EditorPreview on _EditorPaneState {
  Widget _preview() {
    final settings = context.select<VaultController, VaultSettings>(
      (c) => c.settings,
    );
    // The debounced body, so parsing is throttled while typing beside it.
    var text = _previewText;
    if (text == null || text.source != _previewBody) {
      text = _previewText = _PreviewText(_previewBody);
    }
    final theme = Theme.of(context);
    // The same input gives back the very same widget: the framework then
    // skips the whole tree instead of building it again.
    final key = (
      text,
      theme.colorScheme,
      theme.textTheme.bodyMedium,
      theme.dividerColor,
      settings.editorScale,
      settings.readableWidth,
      appLanguage,
    );
    final ready = _previewWidget;
    if (ready != null && key == _previewKey) return ready;
    _previewKey = key;
    return _previewWidget = _buildPreview(settings, text);
  }

  Widget _buildPreview(VaultSettings settings, _PreviewText text) {
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: settings.editorScale,
      maxScaleFactor: settings.editorScale,
      child: _readable(
        settings,
        // One selection over the whole preview, so a drag runs across
        // paragraphs, lists and headings and Ctrl+C / right-click copies it.
        // Markdown's own `selectable` makes each block a separate field.
        Listener(
          onPointerDown: _onPreviewPress,
          onPointerUp: _onPreviewRelease,
          child: SelectionArea(
            key: const Key('preview-selection'),
            child: text.pieces.length == 1
                ? _wholePreview(text)
                : _piecedPreview(text),
          ),
        ),
      ),
    );
  }

  /// The note built whole, not lazily: a lazy list dropped the pieces
  /// scrolled out of view, and with them a selection being dragged past the
  /// screen edge or taken with Ctrl+A.
  Widget _wholePreview(_PreviewText text) {
    return SingleChildScrollView(
      controller: _previewScroll,
      padding: const EdgeInsets.all(16),
      // Inside the scroll view: a Scrollable joins its own pieces with
      // nothing between them, so this has to sit below it.
      child: SelectionContainer(
        delegate: _previewSelection,
        // A picture of its own: scrolling, or a change elsewhere in the
        // window, must not draw the whole note again.
        child: RepaintBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (text.front.properties.isNotEmpty)
                _PropertiesCard(properties: text.front.properties),
              _markdown(text.pieces.single, text.source),
            ],
          ),
        ),
      ),
    );
  }

  /// A very long note, built piece by piece as it scrolls into view.
  Widget _piecedPreview(_PreviewText text) {
    final card = text.front.properties.isNotEmpty ? 1 : 0;
    return ListView.builder(
      controller: _previewScroll,
      padding: const EdgeInsets.all(16),
      itemCount: text.pieces.length + card,
      itemBuilder: (context, i) => i < card
          ? _PropertiesCard(properties: text.front.properties)
          : PreviewPiece(child: _markdown(text.pieces[i - card], text.source)),
    );
  }

  /// Tables drawn quietly: hairline rules between rows instead of a black
  /// grid, a faint wash on every other row, headings left-aligned like their
  /// cells.
  static MarkdownStyleSheet _previewStyle(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    TextStyle heading(double size) =>
        TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: ink);
    final rule = BorderSide(color: ink.withValues(alpha: 0.12), width: 0.8);
    return MarkdownStyleSheet.fromTheme(theme).copyWith(
      // Links and checkboxes in the theme's colour. The symbol font draws the
      // boxes: the emoji one paints them purple whatever the theme.
      a: TextStyle(
        color: theme.colorScheme.primary,
        fontFamilyFallback: ['Segoe UI Symbol'],
      ),
      // Cells sit at the top of their row. Centred, a one-line cell lies
      // below the top of a taller neighbour, and a selection started at
      // that neighbour's first line jumped back to the row's first cell.
      tableVerticalAlignment: TableCellVerticalAlignment.top,
      p: theme.textTheme.bodyMedium?.copyWith(fontSize: 15.5, height: 1.55),
      h1: heading(26),
      h2: heading(22),
      h3: heading(19),
      h1Padding: const EdgeInsets.only(top: 12, bottom: 4),
      h2Padding: const EdgeInsets.only(top: 10, bottom: 2),
      blockSpacing: 12,
      tableBorder: TableBorder(top: rule, bottom: rule, horizontalInside: rule),
      tableHeadAlign: TextAlign.left,
      tableHead: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: ink.withValues(alpha: 0.75),
      ),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 6,
      ),
      tableCellsDecoration: BoxDecoration(color: ink.withValues(alpha: 0.03)),
    );
  }

  /// The note's Markdown, with each table in a block of its own that can be
  /// copied whole (see [TableBlock]).
  Widget _markdown(String rendered, String source) {
    final parts = splitOutTables(rendered);
    if (parts.length == 1 && !parts.single.isTable) {
      return _blocks(rendered, source);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in parts)
          if (part.isTable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TableBlock(
                markdown: part.text,
                child: _markdownBody(part.text, source),
              ),
            )
          else if (part.text.trim().isNotEmpty)
            _blocks(part.text, source),
      ],
    );
  }

  /// Text between the tables: code blocks get a copy button and
  /// `> [!NOTE]` quotes are drawn as callouts.
  Widget _blocks(String rendered, String source) {
    final parts = splitPreviewBlocks(rendered);
    if (parts.length == 1 && parts.single.kind == BlockKind.text) {
      return _markdownBody(rendered, source);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in parts)
          if (part.kind == BlockKind.code)
            CodeBlock(
              code: codeOf(part.text),
              child: _markdownBody(part.text, source),
            )
          else if (part.kind != BlockKind.text)
            Callout(kind: part.kind, child: _markdownBody(part.text, source))
          else if (part.text.trim().isNotEmpty)
            _markdownBody(part.text, source),
      ],
    );
  }

  Widget _markdownBody(String rendered, String source) {
    return MarkdownBody(
      data: rendered,
      styleSheet: _previewStyle(context),
      extensionSet: md.ExtensionSet.gitHubFlavored,
      onTapLink: (text, href, title) => _onLink(href, source),
      sizedImageBuilder: (config) {
        final src = config.uri.toString();
        if (src.startsWith('assets/stickers/')) {
          // Small squircle emoji-style tile — the sticker art is already a
          // square face with no baked-in caption, so just fit it in.
          return ClipRSuperellipse(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Image.asset(src, fit: BoxFit.contain),
            ),
          );
        }
        if (src.startsWith('assets/')) {
          return Image.asset(src, width: 72, height: 72);
        }
        if (src.startsWith('attachments/')) {
          final root = context.read<VaultController>().vaultRoot;
          if (root == null) return Text(config.alt ?? src);
          final name = AttachmentStore.decodeName(
            src.substring('attachments/'.length),
          );
          final file = File(AttachmentStore(root).pathOf(name));
          return _AttachmentThumbnail(file: file, alt: config.alt ?? name);
        }
        return Text(config.alt ?? src);
      },
    );
  }

  // --- links ---

  Future<void> _onLink(String? href, String source) async {
    _linkTapped = DateTime.now();
    if (href == null || href.startsWith('linereminder:')) return;
    if (href.startsWith('checkbox:')) {
      final line = int.tryParse(href.substring('checkbox:'.length));
      // Toggle against the rendered source so the line index matches.
      final toggled = line == null ? null : Checklist.toggleLine(source, line);
      if (toggled != null) _setBody(toggled);
      return;
    }
    if (href.startsWith('note:')) {
      return _openLinkedNote(
        AttachmentStore.decodeName(href.substring('note:'.length)),
      );
    }
    final messenger = ScaffoldMessenger.of(context);
    final root = context.read<VaultController>().vaultRoot;
    final bool opened;
    if (href.startsWith('attachments/') && root != null) {
      final name = AttachmentStore.decodeName(
        href.substring('attachments/'.length),
      );
      opened = await AttachmentStore(root).open(name);
    } else if (isWebLink(href)) {
      opened = await openExternally(href);
    } else if (href.toLowerCase().endsWith('.md')) {
      // `[text](Other note.md)`, as other Markdown programs write it.
      final file = AttachmentStore.decodeName(href).split('/').last;
      return _openLinkedNote(file.substring(0, file.length - 3));
    } else {
      opened = false;
    }
    if (opened) return;
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Could not open: {link}', {'link': href}))),
    );
  }

  /// Follows a `[[link]]`; a note that is not there yet can be made.
  Future<void> _openLinkedNote(String title) async {
    final controller = context.read<VaultController>();
    final wanted = title.toLowerCase();
    for (final n in controller.notes) {
      if (n.titleLower == wanted) return controller.select(n);
    }
    final folder = controller.current == null
        ? ''
        : controller.projectOf(controller.current!);
    final create = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('There is no note "{title}" yet', {'title': title})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Create note')),
          ),
        ],
      ),
    );
    if (create != true) return;
    await controller.createNote(
      title,
      subfolder: folder.isEmpty ? null : folder,
    );
  }

  // --- from reading to writing ---

  void _onPreviewPress(PointerDownEvent event) {
    final last = _lastPress;
    _lastPress = event;
    _doublePress =
        event.buttons == kPrimaryButton &&
        last != null &&
        event.timeStamp - last.timeStamp < kDoubleTapTimeout &&
        (event.position - last.position).distance < kDoubleTapSlop;
  }

  /// A double click in the reading view starts editing at that very place.
  void _onPreviewRelease(PointerUpEvent event) {
    if (!_doublePress || _mode != ViewMode.preview) return;
    _doublePress = false;
    _lastPress = null;
    // Two quick clicks on a checkbox are two clicks on a checkbox.
    if (DateTime.now().difference(_linkTapped) < kDoubleTapTimeout * 2) return;
    final near = _readingEstimate();
    final at = _sourceOffsetAt(event.position, near) ?? near;
    _setMode(ViewMode.edit, at: at);
  }

  /// About where in the text the top of the reading view is, from how far it
  /// is scrolled.
  int _readingEstimate() {
    if (!_previewScroll.hasClients) return 0;
    final position = _previewScroll.position;
    if (position.pixels <= 1 || position.maxScrollExtent <= 0) return 0;
    return (_fullText.length * position.pixels / position.maxScrollExtent)
        .round();
  }

  /// Where in the text the top line of the reading view is.
  int _readingOffset() {
    final near = _readingEstimate();
    if (near == 0) return 0;
    final box = _previewScroll.position.context.notificationContext
        ?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return near;
    for (final y in const [20.0, 60.0, 120.0]) {
      final at = _sourceOffsetAt(box.localToGlobal(Offset(24, y)), near);
      if (at != null) return at;
    }
    return near;
  }

  /// The place in the note's text of what is drawn at [global]: the words
  /// there are looked up in the source, nearest to [near]. Null when nothing
  /// readable is there.
  int? _sourceOffsetAt(Offset global, int near) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final entry in hit.path) {
      final target = entry.target;
      if (target is! RenderParagraph) continue;
      final text = target.text.toPlainText();
      if (text.trim().isEmpty) continue;
      final at = target
          .getPositionForOffset(target.globalToLocal(global))
          .offset
          .clamp(0, text.length);
      final found = findShownText(_fullText, text, at, near);
      if (found != null) return found;
    }
    return null;
  }
}
