part of 'note_list.dart';

/// Left column of the three-column layout: the views (hot tasks, all notes,
/// dashboard, table), the folders and the tags. Picking a folder or a tag
/// sets what the middle column lists; [footer] holds the tool buttons.
class FoldersPane extends StatefulWidget {
  const FoldersPane({
    super.key,
    required this.scope,
    required this.view,
    required this.onScope,
    required this.onHot,
    required this.onDashboard,
    required this.onTable,
    required this.onNewInProject,
    required this.onNewNote,
    required this.onArchive,
    required this.footer,
    this.compact = false,
    this.onToggleCompact,
    this.viewsInBar = false,
    this.onNoteOpened,
  });

  /// A note was opened from the tree.
  final VoidCallback? onNoteOpened;

  final NoteScope scope;

  /// The main area right now: 'notes' | 'hot' | 'dashboard' | 'table'.
  final String view;
  final ValueChanged<NoteScope> onScope;
  final VoidCallback onHot;
  final VoidCallback onDashboard;
  final VoidCallback onTable;
  final void Function(String project) onNewInProject;
  final VoidCallback onNewNote;
  final VoidCallback onArchive;
  final Widget footer;

  /// Icons only, with the names as tooltips.
  final bool compact;

  /// Switches between the wide and the icon column; null when the window is
  /// too narrow for the wide one.
  final VoidCallback? onToggleCompact;

  /// The horizontal layout: the views sit in the top bar, so the column
  /// keeps the folders and shows the tags as chips.
  final bool viewsInBar;

  @override
  State<FoldersPane> createState() => _FoldersPaneState();
}

class _FoldersPaneState extends State<FoldersPane> {
  String? _renaming;

  /// Tags shown before "Show all"; the rest are one click away.
  static const _tagsShown = 12;
  bool _allTags = false;

  /// Tags start folded.
  static bool _tagsOpen = false;

  /// Folders whose notes are shown in the tree ('' is the vault's root).
  static final Set<String> _openFolders = {};
  String? _treePath;

  /// Open folders and tags are remembered between runs.
  static bool _restored = false;

  @override
  void initState() {
    super.initState();
    if (!_restored) unawaited(_restore());
  }

  Future<void> _restore() async {
    _restored = true;
    final saved = await AppState.read('tree');
    if (saved is! Map) return;
    if (saved['open'] case final List<dynamic> open) {
      _openFolders.addAll(open.whereType<String>());
    }
    if (saved['tags'] case final bool tags) _tagsOpen = tags;
    if (mounted) setState(() {});
  }

  void _remember() {
    final known = context.read<VaultController>().projects;
    unawaited(
      AppState.write('tree', {
        'open': [
          for (final f in _openFolders)
            if (f.isEmpty || known.contains(f)) f,
        ],
        'tags': _tagsOpen,
      }),
    );
  }

  bool get _tree => widget.viewsInBar;

  void _toggleFolder(String key) {
    setState(() {
      if (!_openFolders.remove(key)) _openFolders.add(key);
    });
    _remember();
  }

  /// The notes of one folder, newest first, as tree rows.
  Widget _treeNotes(VaultController controller, String folder) => Column(
    children: [
      for (final n in controller.notesByFolder[folder] ?? const <Note>[])
        _treeNote(controller, n, inFolder: true),
    ],
  );

  /// The pinned note last opened from its folder rather than from "Pinned".
  String? _pickedInFolder;

  /// A pinned note is listed twice but marked open once: where it was
  /// clicked, and otherwise under "Pinned".
  bool _marks(VaultController controller, Note n, {required bool inFolder}) {
    if (widget.view != 'notes' || controller.current?.path != n.path) {
      return false;
    }
    if (!controller.isPinned(n.title)) return true;
    final picked =
        _pickedInFolder == n.path &&
        _openFolders.contains(controller.projectOf(n));
    return picked == inFolder;
  }

  Widget _treeNote(
    VaultController controller,
    Note n, {
    bool inFolder = false,
  }) => _TreeNote(
    key: ValueKey('tree-${n.path}'),
    note: n,
    selected: _marks(controller, n, inFolder: inFolder),
    pinned: controller.isPinned(n.title),
    secret: controller.isSecret(n.title),
    onTap: () {
      setState(() => _pickedInFolder = inFolder ? n.path : null);
      controller.select(n);
      widget.onNoteOpened?.call();
    },
  );

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    final notes = controller.notes;
    final onNotes = widget.view == 'notes';

    final counts = {
      for (final e in controller.notesByFolder.entries) e.key: e.value.length,
    };
    final unfiled = counts[''] ?? 0;
    final pinned = notes.where((n) => controller.isPinned(n.title)).length;
    final tagCounts = controller.tagCounts;
    final tags = tagCounts.keys.toList()
      ..sort((a, b) {
        final byCount = tagCounts[b]!.compareTo(tagCounts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    final shownTags = _allTags ? tags : tags.take(_tagsShown).toList();
    final folders = controller.projects;

    bool on(NoteScope s) => onNotes && widget.scope == s;
    if (widget.compact) {
      return _compact(context, controller, on, pinned, unfiled, counts);
    }
    final tagsOpen = _tagsOpen || (onNotes && widget.scope.kind == 'tag');
    // Opening a note from anywhere unfolds its folder in the tree.
    final currentPath = controller.current?.path;
    if (_tree && currentPath != null && currentPath != _treePath) {
      _treePath = currentPath;
      final c = controller.current!;
      _openFolders.add(controller.projectOf(c));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.viewsInBar)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 4),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset('assets/logo.png', width: 24, height: 24),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'BloBnot',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                RefreshButton(style: _compactButton, size: 18),
                if (widget.onToggleCompact != null)
                  IconButton(
                    key: const Key('pane-collapse'),
                    tooltip: tr('Collapse to icons'),
                    style: _compactButton,
                    icon: const Icon(TablerIcons.chevronLeft, size: 18),
                    onPressed: widget.onToggleCompact,
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: FilledButton.icon(
            key: const Key('pane-new-note'),
            icon: const Icon(TablerIcons.plus, size: 18),
            label: Text(tr('New note')),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: widget.onNewNote,
          ),
        ),
        Expanded(
          child: ListView(
            key: const Key('folders-pane'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            children: [
              if (!widget.viewsInBar) ...[
                _PaneRow(
                  key: const Key('rail-hot'),
                  icon: const Icon(
                    TablerIcons.flameFilled,
                    size: 21,
                    color: kHotColor,
                  ),
                  label: tr('Hot tasks'),
                  count: controller.hotInProgressCount,
                  hot: true,
                  active: widget.view == 'hot',
                  onTap: widget.onHot,
                ),
                _PaneRow(
                  icon: const Icon(TablerIcons.alignLeft, size: 20),
                  label: tr('All notes'),
                  count: notes.length,
                  active: on(NoteScope.all),
                  onTap: () => widget.onScope(NoteScope.all),
                ),
                if (pinned > 0)
                  _PaneRow(
                    icon: const Icon(TablerIcons.pin, size: 19),
                    label: tr('Pinned'),
                    count: pinned,
                    active: on(NoteScope.pinned),
                    onTap: () => widget.onScope(NoteScope.pinned),
                  ),
                _PaneRow(
                  icon: const Icon(TablerIcons.layoutDashboard, size: 19),
                  label: tr('Dashboard'),
                  active: widget.view == 'dashboard',
                  onTap: widget.onDashboard,
                ),
                _PaneRow(
                  icon: const Icon(TablerIcons.table, size: 19),
                  label: tr('Table'),
                  tooltip: tr('Table — notes by their fields'),
                  active: widget.view == 'table',
                  onTap: widget.onTable,
                ),
                _PaneRow(
                  icon: const Icon(TablerIcons.archive, size: 19),
                  label: tr('Archive'),
                  active: false,
                  onTap: widget.onArchive,
                ),
              ],
              // Pinned notes and the chosen tag's notes come first in the tree,
              // above the header that names the folders only.
              if (_tree && pinned > 0) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                  child: _label(context, tr('Pinned')),
                ),
                for (final n in notes.where(
                  (n) => controller.isPinned(n.title),
                ))
                  _treeNote(controller, n),
              ],
              if (_tree && onNotes && widget.scope.kind == 'tag') ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: _label(context, '#${widget.scope.value}'),
                      ),
                      IconButton(
                        key: const Key('tree-clear-tag'),
                        tooltip: tr('Show all folders'),
                        style: _compactButton,
                        icon: const Icon(TablerIcons.x, size: 16),
                        onPressed: () => widget.onScope(NoteScope.all),
                      ),
                    ],
                  ),
                ),
                for (final n in notes.where(
                  (n) => widget.scope.contains(controller, n),
                ))
                  _treeNote(controller, n),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 6, 2),
                child: Row(
                  children: [
                    Expanded(child: _label(context, tr('Folders'))),
                    IconButton(
                      tooltip: tr('New folder'),
                      style: _compactButton,
                      icon: const Icon(TablerIcons.folderPlus, size: 17),
                      onPressed: () => newFolderWithDialog(context),
                    ),
                  ],
                ),
              ),
              // Notes at the vault's root, before the folders inside it.
              if (unfiled > 0)
                _PaneRow(
                  icon: Icon(
                    TablerIcons.home,
                    size: 18,
                    color: _muted(context),
                  ),
                  label: tr('Root folder'),
                  count: unfiled,
                  active: !_tree && on(NoteScope.unfiled),
                  open: _tree ? _openFolders.contains('') : null,
                  onTap: _tree
                      ? () => _toggleFolder('')
                      : () => widget.onScope(NoteScope.unfiled),
                ),
              if (_tree && unfiled > 0 && _openFolders.contains(''))
                _treeNotes(controller, ''),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: controller.reorderProjects,
                children: [
                  for (final (i, f) in folders.indexed)
                    _folderRow(context, controller, i, f, counts[f] ?? 0),
                ],
              ),
              // Tags come last and folded: a click on the header opens them.
              // An open tag keeps them unfolded so it stays visible.
              if (widget.viewsInBar && tags.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: _label(context, tr('Tags')),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in shownTags)
                        _TagPill(
                          label: t,
                          selected: on(NoteScope.tag(t)),
                          onTap: () => widget.onScope(NoteScope.tag(t)),
                        ),
                      if (tags.length > _tagsShown)
                        TextButton(
                          onPressed: () => setState(() => _allTags = !_allTags),
                          child: Text(
                            _allTags
                                ? tr('Show fewer')
                                : tr('Show all {count}', {
                                    'count': tags.length,
                                  }),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (!widget.viewsInBar && tags.isNotEmpty) ...[
                InkWell(
                  key: const Key('tags-toggle'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    setState(() => _tagsOpen = !_tagsOpen);
                    _remember();
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Row(
                      children: [
                        _label(context, tr('Tags')),
                        const SizedBox(width: 6),
                        Text(
                          '${tags.length}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: _muted(context),
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          tagsOpen
                              ? TablerIcons.chevronUp
                              : TablerIcons.chevronDown,
                          size: 16,
                          color: _muted(context),
                        ),
                      ],
                    ),
                  ),
                ),
                if (tagsOpen) ...[
                  for (final t in shownTags)
                    _PaneRow(
                      icon: Text(
                        '#',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _muted(context),
                        ),
                      ),
                      label: t,
                      count: tagCounts[t],
                      dense: true,
                      active: on(NoteScope.tag(t)),
                      onTap: () => widget.onScope(NoteScope.tag(t)),
                    ),
                  if (tags.length > _tagsShown)
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => setState(() => _allTags = !_allTags),
                          child: Text(
                            _allTags
                                ? tr('Show fewer')
                                : tr('Show all {count}', {
                                    'count': tags.length,
                                  }),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
        if (!widget.viewsInBar) const Divider(height: 1),
        widget.footer,
      ],
    );
  }

  /// The 64 px column: the same places as icons.
  Widget _compact(
    BuildContext context,
    VaultController controller,
    bool Function(NoteScope) on,
    int pinned,
    int unfiled,
    Map<String, int> counts,
  ) {
    final shell = Theme.of(context).extension<ShellStyle>();
    final primary = Theme.of(context).colorScheme.primary;
    final wash = shell?.activeColor ?? primary.withValues(alpha: 0.14);
    Widget item(
      Widget icon,
      String tip,
      bool active,
      VoidCallback onTap, {
      Key? key,
      Color? ground,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 300),
        child: Material(
          color: ground ?? (active ? wash : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(width: 44, height: 38, child: Center(child: icon)),
          ),
        ),
      ),
    );
    Widget plain(IconData icon) => Icon(icon, size: 19);
    return Column(
      children: [
        const SizedBox(height: 8),
        if (widget.onToggleCompact != null)
          IconButton(
            key: const Key('pane-expand'),
            tooltip: tr('Show folder names'),
            style: _compactButton,
            icon: const Icon(TablerIcons.chevronRight, size: 18),
            onPressed: widget.onToggleCompact,
          ),
        IconButton.filled(
          key: const Key('pane-new-note'),
          tooltip: tr('New note'),
          icon: const Icon(TablerIcons.plus, size: 20),
          onPressed: widget.onNewNote,
        ),
        const RefreshButton(size: 19),
        Expanded(
          child: ListView(
            key: const Key('folders-pane'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Column(
                children: [
                  item(
                    HotBadge(
                      count: controller.hotInProgressCount,
                      child: const Icon(
                        TablerIcons.flameFilled,
                        size: 21,
                        color: kHotColor,
                      ),
                    ),
                    tr('Hot tasks ({count})', {
                      'count': controller.hotInProgressCount,
                    }),
                    widget.view == 'hot',
                    widget.onHot,
                    key: const Key('rail-hot'),
                    ground: hotWash(
                      Theme.of(context),
                      active: widget.view == 'hot',
                    ),
                  ),
                  item(
                    plain(TablerIcons.alignLeft),
                    tr('All notes ({count})', {
                      'count': controller.notes.length,
                    }),
                    on(NoteScope.all),
                    () => widget.onScope(NoteScope.all),
                  ),
                  if (pinned > 0)
                    item(
                      plain(TablerIcons.pin),
                      tr('Pinned ({count})', {'count': pinned}),
                      on(NoteScope.pinned),
                      () => widget.onScope(NoteScope.pinned),
                    ),
                  item(
                    plain(TablerIcons.layoutDashboard),
                    tr('Dashboard'),
                    widget.view == 'dashboard',
                    widget.onDashboard,
                  ),
                  item(
                    plain(TablerIcons.table),
                    tr('Table'),
                    widget.view == 'table',
                    widget.onTable,
                  ),
                  item(
                    plain(TablerIcons.archive),
                    tr('Archive'),
                    false,
                    widget.onArchive,
                  ),
                  const Divider(indent: 12, endIndent: 12),
                  if (unfiled > 0)
                    item(
                      plain(TablerIcons.home),
                      tr('Root folder ({count})', {'count': unfiled}),
                      on(NoteScope.unfiled),
                      () => widget.onScope(NoteScope.unfiled),
                    ),
                  for (final f in controller.projects)
                    item(
                      Icon(
                        TablerIcons.folderFilled,
                        size: 19,
                        color: switch (controller.colorOf(f)) {
                          final c? => kProjectColors[c % kProjectColors.length],
                          null => _muted(context),
                        },
                      ),
                      '$f (${counts[f] ?? 0})',
                      on(NoteScope.folder(f)),
                      () => widget.onScope(NoteScope.folder(f)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        widget.footer,
      ],
    );
  }

  Widget _folderRow(
    BuildContext context,
    VaultController controller,
    int index,
    String folder,
    int count,
  ) {
    final colour = controller.colorOf(folder);
    final scope = NoteScope.folder(folder);
    final isOpen = _tree && _openFolders.contains(folder);
    return Padding(
      key: ValueKey('folder-$folder'),
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _folderRowBody(
            context,
            controller,
            index,
            folder,
            count,
            colour,
            scope,
          ),
          if (isOpen) _treeNotes(controller, folder),
        ],
      ),
    );
  }

  Widget _folderRowBody(
    BuildContext context,
    VaultController controller,
    int index,
    String folder,
    int count,
    int? colour,
    NoteScope scope,
  ) {
    return Padding(
      padding: EdgeInsets.zero,
      child: _renaming == folder
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: InlineTextEditor(
                initial: folder,
                fieldKey: const Key('rename-project-field'),
                helperText: null,
                maxLength: 120,
                style: const TextStyle(fontSize: 13),
                onDone: (v) => _finishRename(folder, v),
              ),
            )
          : _PaneRow(
              icon: ReorderableDragStartListener(
                index: index,
                child: Pulse(
                  enabled: (controller.notesByFolder[folder] ?? const []).any(
                    controller.hasAnyReminder,
                  ),
                  child: Icon(
                    TablerIcons.folderFilled,
                    size: 18,
                    color: colour != null
                        ? kProjectColors[colour % kProjectColors.length]
                        : _muted(context),
                  ),
                ),
              ),
              label: folder,
              // The full name on hover: a long one is cut to the column.
              tooltip: folder,
              count: count,
              active: !_tree && widget.view == 'notes' && widget.scope == scope,
              open: _tree ? _openFolders.contains(folder) : null,
              onTap: _tree
                  ? () => _toggleFolder(folder)
                  : () => widget.onScope(scope),
              menu: PopupMenuButton<String>(
                tooltip: tr('Folder menu'),
                style: _compactButton,
                icon: const Icon(TablerIcons.dots, size: 16),
                onSelected: (v) => switch (v) {
                  'add_note' => widget.onNewInProject(folder),
                  'color' => _pickColor(context, folder),
                  'rename' => setState(() => _renaming = folder),
                  'delete' => _deleteProject(context, folder, count),
                  _ => null,
                },
                itemBuilder: (context) => [
                  PopupMenuItem(value: 'add_note', child: Text(tr('Add note'))),
                  PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                  PopupMenuItem(value: 'color', child: Text(tr('Colour…'))),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr('Delete folder')),
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _finishRename(String folder, String? name) async {
    setState(() => _renaming = null);
    if (name == null || name.trim().isEmpty || name.trim() == folder) return;
    final controller = context.read<VaultController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final wasOpen = widget.scope == NoteScope.folder(folder);
    try {
      final ok = await controller.renameProject(folder, name);
      if (!ok) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              tr('Could not rename: "{name}" is taken', {'name': name}),
            ),
          ),
        );
      } else {
        if (_openFolders.remove(folder)) _openFolders.add(name.trim());
        if (wasOpen) widget.onScope(NoteScope.folder(name.trim()));
      }
    } on Exception catch (e) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('Rename failed: {error}', {'error': e}))),
      );
    }
  }

  static Color _muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  static Widget _label(BuildContext context, String text) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.8,
      color: _muted(context),
    ),
  );
}

/// One entry of the folders column: icon, name, optional count and menu,
/// with a tinted pill when it is what the rest of the window shows. The menu
/// takes the count's place on hover (or keyboard focus), so names get the
/// width the "…" took on every row.
class _PaneRow extends StatefulWidget {
  const _PaneRow({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
    this.menu,
    this.dense = false,
    this.tooltip,
    this.open,
    this.hot = false,
  });

  /// The Hot tasks row: warm ground and ink whether it is open or not.
  final bool hot;

  /// A tree row: true when its notes are shown, false when folded, null for
  /// a row that is not a branch.
  final bool? open;

  final Widget icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int? count;
  final Widget? menu;
  final bool dense;

  /// Longer explanation on hover, when the label alone is terse.
  final String? tooltip;

  @override
  State<_PaneRow> createState() => _PaneRowState();
}

class _PaneRowState extends State<_PaneRow> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final _PaneRow(
      :icon,
      :label,
      :active,
      :onTap,
      :count,
      :menu,
      :dense,
      :tooltip,
      :open,
      :hot,
    ) = widget;
    final showMenu = menu != null && (_hover || _focused);
    final tint = hot
        ? hotInk(Theme.of(context))
        : Theme.of(context).colorScheme.primary;
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.62);
    // The redesigned styles name the wash behind the active item.
    final wash =
        Theme.of(context).extension<ShellStyle>()?.activeColor ??
        tint.withValues(alpha: 0.14);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: hot
            ? hotWash(Theme.of(context), active: active)
            : active
            ? wash
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onHover: (h) => setState(() => _hover = h),
          onFocusChange: (f) => setState(() => _focused = f),
          child: SizedBox(
            height: dense ? 26 : 36,
            child: Row(
              children: [
                const SizedBox(width: 8),
                if (open != null)
                  SizedBox(
                    width: 16,
                    child: Icon(
                      open ? TablerIcons.chevronDown : TablerIcons.chevronRight,
                      size: 16,
                      color: muted,
                    ),
                  ),
                SizedBox(width: 26, child: Center(child: icon)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: dense ? 12 : 13.5,
                      fontWeight: active || hot
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: active || hot ? tint : null,
                    ),
                  ),
                ),
                // Hidden, not removed: an open menu outlives the hover that
                // opened it and still has to deliver the chosen item.
                if (menu != null)
                  Visibility(
                    visible: showMenu,
                    maintainState: true,
                    child: menu,
                  ),
                if (hot && count != null && count > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: HotCount(count),
                  ),
                if (!hot && count != null && !showMenu)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? row : Tooltip(message: tooltip, child: row);
  }
}

/// A tag as a small rounded pill, filled when it is what the list shows.
class _TagPill extends StatelessWidget {
  const _TagPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primary : scheme.primary.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            '# $label',
            style: TextStyle(
              fontSize: 12,
              color: selected ? scheme.onPrimary : scheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// A note under its folder in the tree: its title, a line of text and the
/// date; the menu shows on hover.
class _TreeNote extends StatefulWidget {
  const _TreeNote({
    super.key,
    required this.note,
    required this.selected,
    required this.pinned,
    required this.secret,
    required this.onTap,
  });

  final Note note;
  final bool selected;
  final bool pinned;
  final bool secret;
  final VoidCallback onTap;

  @override
  State<_TreeNote> createState() => _TreeNoteState();
}

class _TreeNoteState extends State<_TreeNote> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final theme = Theme.of(context);
    final shell = theme.extension<ShellStyle>();
    final muted =
        shell?.muted ?? theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final wash =
        shell?.activeColor ?? theme.colorScheme.primary.withValues(alpha: 0.12);
    final controller = context.read<VaultController>();
    final snippet = w.secret ? tr('🔒 Secret note') : firstLineOf(w.note);
    final second =
        '${snippet.isEmpty ? tr('No text yet') : snippet} · '
        '${noteStampLabel(w.note.modified, DateTime.now())}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 6, 0),
      child: Material(
        color: w.selected ? wash : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: w.onTap,
          onHover: (h) => setState(() => _hover = h),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
            child: Row(
              children: [
                Icon(
                  w.secret ? TablerIcons.lock : TablerIcons.fileText,
                  size: 16,
                  color: muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        w.note.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: w.selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      Text(
                        second,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ],
                  ),
                ),
                if (w.pinned && !_hover)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      TablerIcons.pinFilled,
                      size: 12,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                Visibility(
                  visible: _hover || w.selected,
                  maintainState: true,
                  maintainSize: false,
                  child: PopupMenuButton<String>(
                    tooltip: tr('Note actions'),
                    style: _compactButton,
                    icon: const Icon(TablerIcons.dots, size: 16),
                    onSelected: (v) => switch (v) {
                      'pin' => controller.togglePin(w.note.title),
                      'secret' => controller.toggleSecret(w.note.title),
                      'rename' => renameNoteWithDialog(context, w.note),
                      'move' => moveNoteWithDialog(context, w.note),
                      'archive' => controller.archiveNote(w.note),
                      'delete' => deleteNote(context, w.note),
                      _ => null,
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(w.pinned ? tr('Unpin') : tr('Pin to top')),
                      ),
                      PopupMenuItem(
                        value: 'secret',
                        child: Text(
                          w.secret ? tr('Unmark secret') : tr('Mark as secret'),
                        ),
                      ),
                      PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                      PopupMenuItem(
                        value: 'move',
                        child: Text(tr('Move to folder…')),
                      ),
                      PopupMenuItem(
                        value: 'archive',
                        child: Text(tr('Archive')),
                      ),
                      PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
