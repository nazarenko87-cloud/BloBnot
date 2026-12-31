import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import '../services/vault_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../l10n/tr.dart';
import '../main.dart' show kAppVersion;
import '../models/note.dart';
import '../services/settings_store.dart' show AppState;
import '../state/external_files_controller.dart';
import '../state/vault_controller.dart';
import 'dashboard.dart';
import 'editor_pane.dart';
import 'focus_mode.dart';
import 'external_file_view.dart';
import 'graph_view.dart';
import 'calculator_dialog.dart';
import 'hot_tasks_view.dart';
import 'refresh_button.dart';
import 'table_view.dart';
import 'lock_screen.dart';
import 'mobile/mobile_home.dart';
import 'mobile/mobile_pages.dart';
import 'note_list.dart';
import 'open_tabs.dart';
import 'search_dialog.dart';
import 'settings_dialog.dart';
import 'shelf_dialog.dart';
import 'theme.dart';
import 'tabler_icons.dart';

/// A rounded, softly-shadowed floating panel — the building block of the
/// card-based v2.0 shell.
class ShellCard extends StatelessWidget {
  const ShellCard({
    super.key,
    required this.child,
    this.clip = true,
    this.color,
  });

  final Widget child;
  final bool clip;

  /// Card colour; the theme's surface when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shell =
        Theme.of(context).extension<ShellStyle>() ??
        const ShellStyle(flat: false, radius: kCardRadius);
    final radius = BorderRadius.circular(shell.radius);
    // Outer container carries only the soft shadow (no colour), so it does
    // not sit as a coloured DecoratedBox between ListTiles and their Material.
    // The "Lite" style skips the shadow for a hairline border instead —
    // flat, newspaper-column look, cheaper to paint.
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shell.flat ? const [] : cardShadow(dark),
        border: shell.borderColor == null
            ? null
            : Border.all(color: shell.borderColor!),
      ),
      child: Material(
        color: color ?? Theme.of(context).colorScheme.surface,
        borderRadius: radius,
        clipBehavior: clip ? Clip.antiAlias : Clip.none,
        child: child,
      ),
    );
  }
}

/// One full-width rail entry: icon on the left, its name beside it, and a
/// tinted pill when it is the active view.
class _RailRow extends StatelessWidget {
  const _RailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.color,
    required this.height,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final bool active;
  final Color color;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: active ? color.withValues(alpha: 0.18) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                const SizedBox(width: 8),
                SizedBox(width: 32, child: Center(child: icon)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? color : null,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Short hairline that separates the rail's groups (hot / views / tools).
class _RailDivider extends StatelessWidget {
  const _RailDivider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
    child: Divider(height: 1, color: Theme.of(context).dividerColor),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

/// What fills the main area. One value, so two views can never be "on" at
/// once. The graph is separate: a side panel on desktop.
enum _MainView { notes, hot, dashboard, table }

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  // Rail icon sizes: the flame 5% up on its old 30, main views as before,
  // service tools smaller.
  static const double _railHotIcon = 31.5;
  static const double _railMainIcon = 22;
  static const double _railSmallIcon = 20;
  static const double _railLabelsMinWidth = 1100;

  /// Desktop window (DragToMoveArea needs window_manager, which only runs
  /// on Windows and Linux here).
  static final bool _desktop = Platform.isWindows || Platform.isLinux;

  /// A phone keeps the app in memory for days, so without this, changes
  /// made on another device (hot tasks, notes) would only show after a manual
  /// refresh. A short trip away — the share sheet, a notification — does not
  /// warrant re-reading a cloud folder.
  static const _reloadAfterAway = Duration(seconds: 10);
  DateTime? _backgroundedAt;

  /// Rail shows a text label beside each icon. Off by default — the labels
  /// cost the note 120px of width; the chevron at the top brings them back,
  /// and the choice is remembered.
  bool _railLabels = false;

  /// Focus mode: only the note's text (see [FocusModeScope]).
  bool _focus = false;

  void _toggleFocus() => setState(() {
    _focus = !_focus;
    if (_focus) _view = _MainView.notes;
  });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _exit = AppLifecycleListener(onExitRequested: _onExit);
    unawaited(_loadRailLabels());
    unawaited(_loadPane());
  }

  Future<void> _loadRailLabels() async {
    final saved = await AppState.read('rail');
    if (!mounted || saved is! Map || saved['labels'] is! bool) return;
    if (saved['labels'] != _railLabels) {
      setState(() => _railLabels = saved['labels'] as bool);
    }
  }

  void _setRailLabels(bool value) {
    setState(() => _railLabels = value);
    unawaited(AppState.write('rail', {'labels': value}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _exit.dispose();
    super.dispose();
  }

  late final AppLifecycleListener _exit;

  /// How long closing the window may wait for the last save.
  static const _exitPatience = Duration(seconds: 3);

  /// The window is being closed: what was typed in the last second is
  /// written first. If something still is not saved, ask.
  Future<AppExitResponse> _onExit() async {
    final controller = context.read<VaultController>();
    final files = context.read<ExternalFilesController>();
    if (controller.isDirty) {
      await controller.flushPendingSave().timeout(
        _exitPatience,
        onTimeout: () {},
      );
    }
    if (!mounted || (!controller.isDirty && !files.hasUnsaved)) {
      return AppExitResponse.exit;
    }
    final close = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Close without saving?')),
        content: Text(
          controller.isDirty
              ? tr('The last changes to your notes are not saved yet.')
              : tr(
                  'A file opened from outside the notes has changes that '
                  'were not saved as a note.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Close anyway')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Stay')),
          ),
        ],
      ),
    );
    return close == true ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  /// The open note's editor, kept when focus mode moves it, and reachable
  /// from the window's shortcuts wherever the keyboard focus is.
  final _editorKey = GlobalKey();
  EditorCommands? get _editor => switch (_editorKey.currentState) {
    final EditorCommands editor => editor,
    _ => null,
  };

  void _onEditor(void Function(EditorCommands editor) run) {
    final editor = _editor;
    if (editor != null) run(editor);
  }

  /// The last [VaultController.selections] seen: a note opened since then
  /// takes the place of an outside file on screen.
  int? _seenSelections;

  void _leaveOutsideFile(VaultController controller) {
    final seen = _seenSelections;
    _seenSelections = controller.selections;
    if (seen == null || seen == controller.selections) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ExternalFilesController>().deactivate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = context.read<VaultController>();
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _backgroundedAt ??= DateTime.now();
        // Android may kill a paused app before the typing debounce fires.
        unawaited(
          controller.flushPendingSave().then((_) => controller.saveCopy()),
        );
      case AppLifecycleState.resumed:
        final away = _backgroundedAt;
        _backgroundedAt = null;
        if (away != null &&
            controller.hasVault &&
            !controller.locked &&
            DateTime.now().difference(away) >= _reloadAfterAway) {
          unawaited(controller.reload());
        }
      // A desktop window that lost focus: another app — or BloBnot on the
      // other PC, through the synced folder — may change notes meanwhile.
      case AppLifecycleState.inactive:
        _backgroundedAt ??= DateTime.now();
      case AppLifecycleState.detached:
        break;
    }
  }

  bool _showList = true;
  _MainView _view = _MainView.notes;

  /// What the middle column lists in the three-column layout.
  NoteScope _scope = NoteScope.all;

  /// Below this width three columns leave the note too little room; the
  /// window falls back to the classic layout until it is widened again.
  static const double _columnsMinWidth = 1000;

  /// The folders column shows icons only (remembered between runs).
  bool _compactPane = false;

  /// In a narrow window the list and the note take turns; this says which.
  /// The open note wins at first, as in a wide window.
  bool _narrowEditing = true;
  String? _narrowPath;

  Future<void> _loadPane() async {
    final saved = await AppState.read('pane');
    if (!mounted || saved is! Map) return;
    setState(() {
      if (saved['compact'] case final bool compact) _compactPane = compact;
      if (saved['graph'] case final num graph) {
        _graphFraction = graph.toDouble().clamp(0.18, 0.72);
      }
      if (saved['widths'] case final Map widths) {
        for (final e in widths.entries) {
          if (e.value case final num width) {
            _widths['${e.key}'] = width.toDouble();
          }
        }
      }
    });
  }

  void _savePane() => unawaited(
    AppState.write('pane', {
      'compact': _compactPane,
      'graph': _graphFraction,
      'widths': _widths,
    }),
  );

  void _toggleCompactPane() {
    setState(() => _compactPane = !_compactPane);
    _savePane();
  }

  /// Column widths set by dragging the line beside them, by column name.
  final Map<String, double> _widths = {};

  double _width(BuildContext context, String column, double normal) {
    // Never so wide that the note is squeezed out.
    final most = MediaQuery.sizeOf(context).width * 0.38;
    return (_widths[column] ?? normal).clamp(180.0, most < 180 ? 180 : most);
  }

  /// The line to the right of [column]: drag it to resize the column.
  Widget _resizer(
    BuildContext context,
    String column,
    double normal, {
    double width = kShellGap,
    bool line = false,
  }) => _DragHandle(
    key: Key('resize-$column'),
    width: width,
    line: line,
    onDrag: (dx) =>
        setState(() => _widths[column] = _width(context, column, normal) + dx),
    onEnd: _savePane,
  );

  bool get _showDashboard => _view == _MainView.dashboard;
  bool get _showHot => _view == _MainView.hot;
  bool get _showTable => _view == _MainView.table;

  /// Switch the main area. On a phone the graph is a full-screen view too,
  /// so any other view replaces it there.
  void _go(_MainView view) {
    final phone = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
    setState(() {
      _view = view;
      if (phone) _showGraph = false;
    });
  }

  /// Back to the editor from any full-screen view. On desktop the graph
  /// panel stays as it was.
  void _showNotes() => _go(_MainView.notes);

  bool _showGraph = false;
  // Graph pane width as a fraction of the editor+graph area (18%–72%).
  double _graphFraction = 0.32;
  bool _dueDialogShowing = false;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();

    if (controller.locked) return const LockScreen();

    _maybeShowDueReminder(controller);
    _leaveOutsideFile(controller);

    // Still opening the last vault: show the page colour, not the "choose a
    // folder" screen or an empty shell that fills in a moment later.
    if (controller.booting ||
        (controller.loading && controller.notes.isEmpty)) {
      return const Scaffold(body: SizedBox.expand());
    }

    if (!controller.hasVault) {
      return Scaffold(
        body: _NoVault(
          onOpen: () => _pickVault(context),
          error: controller.openError,
          onRetry: controller.bootstrap,
        ),
      );
    }

    if (MediaQuery.sizeOf(context).width < kMobileBreakpoint) {
      return _mobileHome(context);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
            _quickSwitcher(context),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _newNote(context, initialProject: _scope.folder ?? ''),
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () =>
            _onEditor((e) => e.toggleReading()),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _editor == null
            ? _quickSwitcher(context)
            : _onEditor((e) => e.find()),
        const SingleActivator(LogicalKeyboardKey.keyH, control: true): () =>
            _onEditor((e) => e.find(replace: true)),
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
            refreshVault(context),
        // Tabs: close the open note, cycle through the open ones.
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
          final files = context.read<ExternalFilesController>();
          final file = files.active;
          if (file != null) {
            closeExternalFile(context, file);
            return;
          }
          final c = context.read<VaultController>();
          final path = c.current?.path;
          if (path != null) c.closeTab(path);
        },
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
            _cycleTab(context, 1),
        const SingleActivator(
          LogicalKeyboardKey.tab,
          control: true,
          shift: true,
        ): () =>
            _cycleTab(context, -1),
        const CtrlPeriodKeyActivator(): _toggleFocus,
        if (_focus)
          const SingleActivator(LogicalKeyboardKey.escape): _toggleFocus,
      },
      // A focus node of its own, so the shortcuts above also work while
      // nothing inside (no text field) holds the keyboard focus.
      child: Focus(
        autofocus: true,
        child: FocusModeScope(
          active: _focus,
          toggle: _toggleFocus,
          child: _focus ? _focusLayout() : _shell(context),
        ),
      ),
    );
  }

  /// Focus mode: the open note alone, edge to edge.
  Widget _focusLayout() => Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(kShellGap),
      child: ShellCard(child: EditorPane(key: _editorKey)),
    ),
  );

  Widget _shell(BuildContext context) {
    final layout = context.select<VaultController, String>(
      (c) => c.settings.layout,
    );
    if (layout == 'columns') return _columnsShell(context);
    if (layout == 'horizontal') {
      return _columnsShell(
        context,
        // A narrow window has no room for the bar: icons at the side.
        bar: MediaQuery.sizeOf(context).width >= _columnsMinWidth,
      );
    }
    // Card-based v2.0 shell: floating rounded panels on the page colour.
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(kShellGap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _rail(context),
            const SizedBox(width: kShellGap),
            Expanded(
              child: switch (_view) {
                _MainView.hot => HotTasksView(
                  card: (child) => ShellCard(child: child),
                ),
                _MainView.table => NoteTableView(
                  card: (child) => ShellCard(child: child),
                  onOpenNote: _showNotes,
                ),
                _MainView.dashboard => ShellCard(
                  child: DashboardView(onOpenNote: _showNotes),
                ),
                _MainView.notes => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_showList) ...[
                      SizedBox(
                        width: _width(context, 'list', 260),
                        child: ShellCard(
                          child: NoteList(
                            onNew: () => _newNote(context),
                            onNewInProject: (project) =>
                                _newNote(context, initialProject: project),
                          ),
                        ),
                      ),
                      _resizer(context, 'list', 260),
                    ],
                    Expanded(child: _editorAndGraph(context)),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Three-column layout: folders and views | the notes of the chosen
  /// folder or tag, with their first line | the open note.
  Widget _columnsShell(BuildContext context, {bool bar = false}) {
    final controller = context.watch<VaultController>();
    final narrow = MediaQuery.sizeOf(context).width < _columnsMinWidth;
    final compact = !bar && (narrow || _compactPane);
    // Opening a note by any route (quick switcher, a link, the dashboard)
    // turns a narrow window to the note.
    final path = controller.current?.path;
    if (_narrowPath != null && path != null && path != _narrowPath) {
      _narrowEditing = true;
    }
    _narrowPath = path;
    // A folder that was renamed or deleted elsewhere falls back to all notes.
    final scope = _scope.isValidIn(controller) ? _scope : NoteScope.all;
    final pane = FoldersPane(
      scope: scope,
      view: _view.name,
      onScope: (s) => setState(() {
        _scope = s;
        _view = _MainView.notes;
        _narrowEditing = false;
      }),
      compact: compact,
      onToggleCompact: narrow ? null : _toggleCompactPane,
      // The tree lists notes beside every view: picking one shows it.
      onNoteOpened: _showNotes,
      onHot: () => _go(_MainView.hot),
      onDashboard: () => _go(_MainView.dashboard),
      onTable: () => _go(_MainView.table),
      onNewInProject: (project) => _newNote(context, initialProject: project),
      onNewNote: () => _newNote(context),
      onArchive: () => showArchiveDialog(context),
      viewsInBar: bar,
      footer: bar
          ? const SizedBox(height: 4)
          : _columnsTools(context, vertical: compact),
    );
    if (bar) return _horizontalShell(context, pane);
    final paneColor = Theme.of(context).extension<ShellStyle>()?.paneColor;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Navigation sits on the window itself, not on a card: one frame
        // fewer, and the list and the note read as the work surface.
        SizedBox(
          width: compact ? 64 : _width(context, 'folders', 228),
          child: Material(
            color: paneColor ?? Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: pane,
          ),
        ),
        if (compact)
          const SizedBox(width: kShellGap)
        else
          _resizer(context, 'folders', 228),
        Expanded(
          child: switch (_view) {
            _MainView.hot => HotTasksView(
              card: (child) => ShellCard(child: child),
            ),
            _MainView.table => NoteTableView(
              card: (child) => ShellCard(child: child),
              onOpenNote: _showNotes,
            ),
            _MainView.dashboard => ShellCard(
              child: DashboardView(onOpenNote: _showNotes),
            ),
            _MainView.notes when narrow => _narrowNotes(context, scope),
            _MainView.notes => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: _width(context, 'notes', 300),
                  child: _notesColumn(context, scope),
                ),
                _resizer(context, 'notes', 300),
                // The notes column is the way back to a note, so the tab
                // strip is left out here.
                Expanded(child: _editorAndGraph(context, tabs: false)),
              ],
            ),
          },
        ),
      ],
    );
    return Scaffold(
      body: Padding(padding: const EdgeInsets.all(kShellGap), child: row),
    );
  }

  /// The theme [_flat] was made from, and [_flat] itself.
  static ThemeData? _flatFrom;
  static ThemeData? _flat;

  /// The horizontal layout, kept bare: no cards, no shadows, thin lines
  /// between a top bar, a tree of folders and notes, and the open note.
  Widget _horizontalShell(BuildContext context, Widget pane) {
    final theme = Theme.of(context);
    final shell = theme.extension<ShellStyle>();
    final line = theme.dividerColor;
    // Cards inside draw flat: square, no shadow, no outline. Kept while the
    // theme says the same (Theme.of may give an equal but new object): a new
    // one on every rebuild made the whole open note build again.
    if (_flat == null || _flatFrom != theme) {
      _flatFrom = theme;
      _flat = null;
    }
    final flat = _flat ??= theme.copyWith(
      extensions: [
        ShellStyle(
          flat: true,
          radius: 0,
          reducedMotion: shell?.reducedMotion ?? false,
          paneColor: shell?.paneColor,
          listColor: shell?.listColor,
          activeColor: shell?.activeColor,
          muted: shell?.muted,
        ),
      ],
    );
    return Theme(
      data: flat,
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _topBar(context),
            Divider(height: 1, color: line),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: _width(context, 'tree', 280),
                    child: ColoredBox(
                      color: shell?.paneColor ?? theme.colorScheme.surface,
                      child: pane,
                    ),
                  ),
                  _resizer(context, 'tree', 280, width: 5, line: true),
                  Expanded(
                    child: switch (_view) {
                      _MainView.hot => HotTasksView(card: (child) => child),
                      _MainView.table => NoteTableView(
                        card: (child) => child,
                        onOpenNote: _showNotes,
                      ),
                      _MainView.dashboard => DashboardView(
                        onOpenNote: _showNotes,
                      ),
                      _MainView.notes => _editorAndGraph(context, tabs: false),
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The top bar: the name, the views, search and the tools — text and
  /// icons only, one thin line under it.
  Widget _topBar(BuildContext context) {
    final controller = context.watch<VaultController>();
    final theme = Theme.of(context);
    final muted =
        theme.extension<ShellStyle>()?.muted ??
        theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final labels = MediaQuery.sizeOf(context).width >= 1300;
    Widget view(
      IconData icon,
      String label,
      bool active,
      VoidCallback onTap, {
      Key? key,
    }) {
      final color = active ? theme.colorScheme.primary : muted;
      return Tooltip(
        message: labels ? '' : label,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                if (labels) ...[
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: color,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      key: const Key('top-bar'),
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset('assets/logo.png', width: 22, height: 22),
          ),
          const SizedBox(width: 8),
          const Text(
            'BloBnot',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 20),
          view(
            TablerIcons.alignLeft,
            tr('Notes'),
            _view == _MainView.notes,
            () => _go(_MainView.notes),
          ),
          _hotTab(context, controller.hotInProgressCount, labels),
          view(
            TablerIcons.layoutDashboard,
            tr('Dashboard'),
            _showDashboard,
            () => _go(_MainView.dashboard),
          ),
          view(
            TablerIcons.table,
            tr('Table'),
            _showTable,
            () => _go(_MainView.table),
          ),
          view(
            TablerIcons.archive,
            tr('Archive'),
            false,
            () => showArchiveDialog(context),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                // The field opens the quick switcher, as Ctrl+P does.
                child: OutlinedButton(
                  key: const Key('bar-search'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(34),
                    foregroundColor: muted,
                    side: BorderSide(color: theme.dividerColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () => _quickSwitcher(context),
                  child: Row(
                    children: [
                      Icon(TablerIcons.search, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('Search notes…'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('Ctrl+P', style: TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          RefreshButton(
            key: const Key('bar-refresh'),
            labelled: labels,
            style: labels
                ? OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    foregroundColor: theme.colorScheme.primary,
                    side: BorderSide(color: theme.dividerColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  )
                : null,
          ),
          IconButton(
            tooltip: _showGraph ? tr('Hide graph') : tr('Show graph'),
            isSelected: _showGraph,
            icon: const Icon(TablerIcons.affiliate, size: 19),
            onPressed: () => setState(() {
              _showGraph = !_showGraph;
              if (_showGraph) _view = _MainView.notes;
            }),
          ),
          IconButton(
            tooltip: tr('Settings'),
            icon: const Icon(TablerIcons.settings, size: 19),
            onPressed: () => showSettingsDialog(context),
          ),
          Builder(
            builder: (context) => IconButton(
              tooltip: tr('More'),
              icon: const Icon(TablerIcons.dots, size: 19),
              onPressed: () => _moreMenu(context),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  /// Hot tasks in the top bar: orange whether open or not, unlike the other
  /// views, and the number stays when the names are hidden.
  Widget _hotTab(BuildContext context, int count, bool labels) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: labels ? '' : tr('Hot tasks ({count})', {'count': count}),
        child: Material(
          color: hotWash(theme, active: _showHot),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: _showHot
                ? const BorderSide(color: kHotColor, width: 1.5)
                : BorderSide.none,
          ),
          child: InkWell(
            key: const Key('rail-hot'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => _go(_MainView.hot),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    TablerIcons.flameFilled,
                    size: 18,
                    color: kHotColor,
                  ),
                  if (labels) ...[
                    const SizedBox(width: 6),
                    Text(
                      tr('Hot tasks'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: hotInk(theme),
                      ),
                    ),
                  ],
                  if (count > 0) ...[const SizedBox(width: 6), HotCount(count)],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _notesColumn(BuildContext context, NoteScope scope) => ShellCard(
    color: Theme.of(context).extension<ShellStyle>()?.listColor,
    child: NoteList(
      key: const Key('notes-column-list'),
      scope: scope,
      onNew: () => _newNote(context),
      onNewInProject: (project) => _newNote(context, initialProject: project),
      onNoteOpened: () => setState(() => _narrowEditing = true),
    ),
  );

  /// Below [_columnsMinWidth] the list and the open note take turns, so
  /// neither is squeezed into a sliver.
  Widget _narrowNotes(BuildContext context, NoteScope scope) {
    final current = context.read<VaultController>().current;
    if (!_narrowEditing || current == null) {
      return _notesColumn(context, scope);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('back-to-notes'),
            icon: const Icon(TablerIcons.arrowLeft, size: 18),
            label: Text(tr('Notes')),
            onPressed: () => setState(() => _narrowEditing = false),
          ),
        ),
        Expanded(child: _editorAndGraph(context, tabs: false)),
      ],
    );
  }

  /// Tool buttons at the foot of the folders column.
  Widget _columnsTools(BuildContext context, {bool vertical = false}) {
    Widget tool(
      IconData icon,
      String tip,
      VoidCallback onTap, {
      bool on = false,
    }) => IconButton(
      tooltip: tip,
      isSelected: on,
      iconSize: 20,
      // Five 48 px buttons do not fit the 228 px column; 38 px ones do.
      style: IconButton.styleFrom(
        minimumSize: const Size.square(38),
        fixedSize: const Size.square(38),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: on
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
            : null,
      ),
      icon: Icon(icon),
      onPressed: onTap,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Flex(
        direction: vertical ? Axis.vertical : Axis.horizontal,
        mainAxisSize: vertical ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          tool(
            TablerIcons.boltFilled,
            tr('Quick switcher (Ctrl+P)'),
            () => _quickSwitcher(context),
          ),
          tool(
            TablerIcons.affiliate,
            _showGraph ? tr('Hide graph') : tr('Show graph'),
            () => setState(() {
              _showGraph = !_showGraph;
              if (_showGraph) _view = _MainView.notes;
            }),
            on: _showGraph,
          ),
          tool(
            TablerIcons.settings,
            tr('Settings'),
            () => showSettingsDialog(context),
          ),
          Builder(
            builder: (context) =>
                tool(TablerIcons.dots, tr('More'), () => _moreMenu(context)),
          ),
        ],
      ),
    );
  }

  /// Ctrl+Tab / Ctrl+Shift+Tab: next / previous open note, wrapping round.
  void _cycleTab(BuildContext context, int step) {
    final c = context.read<VaultController>();
    final tabs = c.openTabs;
    if (tabs.length < 2) return;
    final at = tabs.indexWhere((n) => n.path == c.current?.path);
    c.select(tabs[(at + step) % tabs.length]);
  }

  Widget _rail(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final shell = Theme.of(context).extension<ShellStyle>();
    final compact = shell?.compactIcons ?? false;
    // Three sizes, so the eye lands on what matters: the Hot tasks flame
    // largest, the main views (notes, list, dashboard, table) medium, and
    // the service tools small. Sized so the whole rail fits without
    // scrolling in any ordinary window.
    // Labels need room: below ~1100px the editor card would be squeezed
    // (its header row overflows), so a narrower window keeps icons only.
    final wide = MediaQuery.sizeOf(context).width >= _railLabelsMinWidth;
    final labels = _railLabels && wide;
    Widget item(
      IconData icon,
      String tip,
      bool active,
      VoidCallback onTap, {
      bool small = false,
      String? label,
    }) {
      final size = small ? _railSmallIcon : _railMainIcon;
      if (labels && label != null) {
        return Tooltip(
          message: tip,
          waitDuration: const Duration(milliseconds: 600),
          child: _RailRow(
            icon: Icon(
              icon,
              size: shell?.icon(size) ?? size,
              color: active ? accent : null,
            ),
            label: label,
            active: active,
            color: accent,
            height: small ? 34 : 40,
            onTap: onTap,
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.symmetric(vertical: small ? 0 : 2),
        child: IconButton(
          tooltip: tip,
          isSelected: active,
          visualDensity: small ? VisualDensity.compact : null,
          style: IconButton.styleFrom(
            backgroundColor: active ? accent.withValues(alpha: 0.18) : null,
            minimumSize: Size.square(small ? 32 : 40),
            padding: EdgeInsets.all(small ? 6 : 8),
          ),
          icon: Icon(
            icon,
            size: shell?.icon(size) ?? size,
            color: active ? accent : null,
          ),
          onPressed: onTap,
        ),
      );
    }

    final mark = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        'B',
        style: TextStyle(
          color: onAccent(accent),
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
    );
    final labelsToggle = IconButton(
      key: const Key('rail-labels-toggle'),
      tooltip: labels ? tr('Hide labels') : tr('Show labels'),
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      icon: Icon(labels ? TablerIcons.chevronLeft : TablerIcons.chevronRight),
      onPressed: () => _setRailLabels(!labels),
    );
    final hotCount = context.watch<VaultController>().hotInProgressCount;
    final top = [
      // App mark at the very top of the rail; the labels switch sits beside
      // it (or right under it when the rail is narrow).
      if (labels)
        Padding(
          padding: const EdgeInsets.only(left: 11, right: 2),
          child: Row(children: [mark, const Spacer(), labelsToggle]),
        )
      else ...[
        mark,
        if (wide) labelsToggle,
      ],
      SizedBox(height: compact ? 8 : 10),
      // Hot tasks sit first and larger than the other rail items.
      if (labels)
        _RailRow(
          key: const Key('rail-hot'),
          icon: HotBadge(
            count: hotCount,
            child: const Icon(
              TablerIcons.flameFilled,
              size: _railHotIcon,
              color: kHotColor,
            ),
          ),
          label: tr('Hot tasks'),
          active: _showHot,
          color: kHotColor,
          height: 52,
          onTap: () => _go(_MainView.hot),
        )
      else
        HotBadge(
          count: hotCount,
          child: IconButton(
            key: const Key('rail-hot'),
            tooltip: tr('Hot tasks'),
            isSelected: _showHot,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(50),
              backgroundColor: _showHot
                  ? kHotColor.withValues(alpha: 0.18)
                  : null,
            ),
            icon: const Icon(
              TablerIcons.flameFilled,
              size: _railHotIcon,
              color: kHotColor,
            ),
            onPressed: () => _go(_MainView.hot),
          ),
        ),
      const _RailDivider(),
      // One entry for notes: from another view it opens them, and on the
      // notes view it shows or hides the list (was a second rail item).
      item(
        TablerIcons.fileText,
        _view != _MainView.notes
            ? tr('Notes')
            : (_showList
                  ? tr('Notes — hide the list')
                  : tr('Notes — show the list')),
        _view == _MainView.notes,
        () => _view == _MainView.notes
            ? setState(() => _showList = !_showList)
            : _showNotes(),
        label: tr('Notes'),
      ),
      item(
        TablerIcons.layoutDashboard,
        tr('Dashboard'),
        _showDashboard,
        () => _go(_MainView.dashboard),
        label: tr('Dashboard'),
      ),
      item(
        TablerIcons.table,
        tr('Table — notes by their fields'),
        _showTable,
        () => _go(_MainView.table),
        label: tr('Table'),
      ),
    ];

    final tools = [
      item(
        TablerIcons.refresh,
        '${tr('Refresh from disk')} (Ctrl+R)',
        false,
        () => refreshVault(context),
        small: true,
        label: tr('Refresh'),
      ),
      item(
        TablerIcons.boltFilled,
        tr('Quick switcher (Ctrl+P)'),
        false,
        () => _quickSwitcher(context),
        small: true,
        label: tr('Quick switcher'),
      ),
      item(
        TablerIcons.affiliate,
        _showGraph ? tr('Hide graph') : tr('Show graph'),
        _showGraph,
        () => setState(() {
          _showGraph = !_showGraph;
          // The graph is a panel beside the editor.
          if (_showGraph) _view = _MainView.notes;
        }),
        small: true,
        label: tr('Graph'),
      ),
      item(
        TablerIcons.settings,
        tr('Settings'),
        false,
        () => showSettingsDialog(context),
        small: true,
        label: tr('Settings'),
      ),
      // Commands used now and then: one menu instead of five rail rows.
      Builder(
        builder: (context) => item(
          TablerIcons.dots,
          tr('More'),
          false,
          () => _moreMenu(context),
          small: true,
          label: tr('More'),
        ),
      ),
    ];

    return ShellCard(
      child: SizedBox(
        width: labels ? 176 : 56,
        // Main views at the top, tools at the bottom, free space between.
        // Only a window too short for all of them scrolls, as a last resort.
        child: CustomScrollView(
          key: const Key('rail'),
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    ...top,
                    // The free stretch of the rail drags the window too —
                    // a second handle for when the title bar is out of reach.
                    Expanded(
                      child: _desktop
                          ? const DragToMoveArea(child: SizedBox.expand())
                          : const SizedBox.shrink(),
                    ),
                    const _RailDivider(),
                    ...tools,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _moreMenu(BuildContext anchor) async {
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(anchor).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(
      box.size.topRight(Offset.zero),
      ancestor: overlay,
    );
    PopupMenuItem<VoidCallback> entry(
      IconData icon,
      String text,
      VoidCallback run, {
      String? shortcut,
    }) => PopupMenuItem(
      value: run,
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, size: 18),
        title: Text(text),
        trailing: shortcut == null
            ? null
            : Text(shortcut, style: TextStyle(color: Colors.grey.shade500)),
      ),
    );
    final run = await showMenu<VoidCallback>(
      context: anchor,
      position: RelativeRect.fromLTRB(
        at.dx + 4,
        at.dy - 280,
        overlay.size.width - at.dx,
        0,
      ),
      items: [
        entry(
          TablerIcons.arrowsDiagonal,
          tr('Focus mode'),
          _toggleFocus,
          shortcut: 'Ctrl+.',
        ),
        entry(
          TablerIcons.refresh,
          tr('Refresh from disk'),
          () => refreshVault(context),
          shortcut: 'Ctrl+R',
        ),
        entry(
          TablerIcons.fileImport,
          tr('Open file (.txt / .md)'),
          () => _openExternalFile(context),
        ),
        entry(
          TablerIcons.calculator,
          tr('Calculator'),
          () => showCalculatorDialog(context),
        ),
        entry(TablerIcons.maximize, tr('Fullscreen'), () async {
          final fs = await windowManager.isFullScreen();
          await windowManager.setFullScreen(!fs);
        }),
        entry(TablerIcons.infoCircle, tr('About'), () => _showAbout(context)),
      ],
    );
    run?.call();
  }

  /// Phone layout: a Keep-style card list (see [MobileHome]); notes and
  /// every other view open as their own pages with a back arrow.
  Widget _mobileHome(BuildContext context) => MobileHome(
    onOpenFile: () => _openExternalFileMobile(context),
    onAbout: () => _showAbout(context),
  );

  /// On a phone an opened file gets its own page instead of the editor area.
  Future<void> _openExternalFileMobile(BuildContext context) async {
    await _openExternalFile(context);
    if (!context.mounted) return;
    if (!context.read<ExternalFilesController>().hasOpenFiles) return;
    await pushMobilePage(
      context,
      title: tr('Files'),
      body: const Column(
        children: [
          ExternalFileTabs(),
          Expanded(child: ExternalFileViewer()),
        ],
      ),
    );
  }

  /// Search over all notes (Ctrl+P): titles and texts.
  Future<void> _quickSwitcher(BuildContext context) async {
    final hit = await showSearchDialog(context);
    if (hit != null && mounted) _openNote(hit.note, text: hit.text);
  }

  /// Show the "reminder due" alert exactly once per firing.
  void _maybeShowDueReminder(VaultController controller) {
    final title = controller.dueReminderTitle;
    if (title == null || _dueDialogShowing) return;
    _dueDialogShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await _showDue(controller, title);
      } finally {
        _dueDialogShowing = false;
      }
    });
  }

  Future<void> _showDue(VaultController controller, String title) async {
    final note = controller.dueReminderNote;
    final now = DateTime.now();
    final later = {
      tr('10 minutes'): now.add(const Duration(minutes: 10)),
      tr('1 hour'): now.add(const Duration(hours: 1)),
      tr('Tomorrow at 9:00'): DateTime(now.year, now.month, now.day + 1, 9),
    };
    final answer = await showDialog<({DateTime? until, bool open})>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(TablerIcons.bellRingingFilled, size: 36),
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Reminder is due.')),
            const SizedBox(height: 16),
            Text(
              tr('Remind me again in:'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final e in later.entries)
                  ActionChip(
                    label: Text(e.key),
                    onPressed: () =>
                        Navigator.pop(context, (until: e.value, open: false)),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          if (note != null)
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, (until: null, open: true)),
              child: Text(tr('Open note')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    await controller.dismissDueReminder(snoozeUntil: answer?.until);
    if (answer == null || !answer.open || note == null || !mounted) return;
    if (MediaQuery.sizeOf(context).width < kMobileBreakpoint) {
      await openNoteScreen(context, note);
    } else {
      _openNote(note);
    }
  }

  /// Shows [note] in the main area, at the first place of [text] if given.
  void _openNote(Note note, {String? text}) {
    final controller = context.read<VaultController>();
    controller.select(
      controller.notes.firstWhere(
        (n) => n.path == note.path,
        orElse: () => note,
      ),
    );
    _showNotes();
    if (text == null) return;
    // Two frames: one brings the note into the editor, and a very long one
    // follows with its text in the next.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onEditor((e) => e.find(text: text));
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  Widget _editorAndGraph(BuildContext context, {bool tabs = true}) {
    final files = context.watch<ExternalFilesController>();
    final outside = files.active != null;
    final editorCard = ShellCard(
      child: Column(
        children: [
          if (files.hasOpenFiles) const ExternalFileTabs(),
          if (tabs && !outside) const OpenTabs(),
          Expanded(
            child: outside
                ? const ExternalFileViewer()
                : EditorPane(key: _editorKey),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final total = constraints.maxWidth;
        if (!_showGraph) {
          // Toggled back on from the rail's "Show graph" icon.
          return editorCard;
        }
        // Guard the clamp: on a very narrow area (total-260 < 180) the upper
        // bound would fall below the lower one and throw.
        final upper = (total - 260) > 180.0 ? (total - 260) : 180.0;
        final graphWidth = (total * _graphFraction).clamp(180.0, upper);
        return Row(
          children: [
            Expanded(child: editorCard),
            _DragHandle(
              onDrag: (dx) => setState(() {
                _graphFraction = (_graphFraction - dx / total).clamp(
                  0.18,
                  0.72,
                );
              }),
              onEnd: _savePane,
            ),
            SizedBox(
              width: graphWidth,
              child: ShellCard(
                child: GraphView(
                  onHide: () => setState(() => _showGraph = false),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Opens a .txt/.md file from anywhere on disk in its own tab, separate
  /// from the vault's notes — "Save to notes" imports it explicitly.
  Future<void> _openExternalFile(BuildContext context) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Text / Markdown', extensions: ['txt', 'md']),
      ],
    );
    if (file == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ExternalFilesController>().open(file.path);
    } on IOException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Could not open: {error}', {'error': e}))),
      );
      return;
    }
    if (mounted) _showNotes();
  }

  Future<void> _pickVault(BuildContext context) async {
    final dir = await pickVaultId();
    if (dir == null || !context.mounted) return;
    final controller = context.read<VaultController>();
    await controller.openVault(dir);
    final error = controller.openError;
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), duration: const Duration(seconds: 6)),
      );
    }
  }

  Future<void> _newNote(
    BuildContext context, {
    String initialProject = '',
  }) async {
    final controller = context.read<VaultController>();
    final templates = await controller.loadTemplates();
    if (!context.mounted) return;
    final ctrl = TextEditingController();
    String project = initialProject;
    String templateTitle = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('New note')),
        content: StatefulBuilder(
          builder: (context, setDialogState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(hintText: tr('Note title')),
                onSubmitted: (_) => Navigator.pop(context, true),
              ),
              if (controller.projects.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: project,
                  decoration: InputDecoration(
                    labelText: tr('Folder'),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(value: '', child: Text(tr('Root folder'))),
                    for (final name in controller.projects)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (v) => setDialogState(() => project = v ?? ''),
                ),
              ],
              if (templates.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: templateTitle,
                  decoration: InputDecoration(
                    labelText: tr('Template'),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('(blank)')),
                    for (final t in templates)
                      DropdownMenuItem(value: t.title, child: Text(t.title)),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => templateTitle = v ?? ''),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Create')),
          ),
        ],
      ),
    );
    final title = ctrl.text.trim();
    if (ok != true || title.isEmpty || !context.mounted) return;
    String? body;
    if (templateTitle.isNotEmpty) {
      final tpl = templates.firstWhere((t) => t.title == templateTitle);
      // Substitute the template's own heading for the new note's title.
      body = tpl.body.replaceFirst('# ${tpl.title}', '# $title');
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await controller.createNote(
        title,
        subfolder: project.isEmpty ? null : project,
        body: body,
      );
      if (mounted) _showNotes();
    } on IOException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr('Could not create the note: {error}', {'error': e})),
        ),
      );
    }
  }

  void _showAbout(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/logo.png', width: 96),
            const SizedBox(height: 12),
            const Text(
              'BloBnot',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            Text(
              'v$kAppVersion',
              style: TextStyle(color: Colors.grey.shade500),
            ),
            const SizedBox(height: 8),
            Text(tr('Created by Nazarenko Andrii')),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }
}

/// The strip between two columns: drag it to move the border. Its line is
/// always there with [line], else only under the pointer.
class _DragHandle extends StatefulWidget {
  const _DragHandle({
    super.key,
    required this.onDrag,
    required this.onEnd,
    this.width = 6,
    this.line = true,
  });

  final void Function(double dx) onDrag;
  final VoidCallback onEnd;
  final double width;
  final bool line;

  @override
  State<_DragHandle> createState() => _DragHandleState();
}

class _DragHandleState extends State<_DragHandle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
        onHorizontalDragEnd: (_) => widget.onEnd(),
        child: SizedBox(
          width: widget.width,
          child: Center(
            child: Container(
              width: _hover ? 2 : 1,
              color: _hover
                  ? theme.colorScheme.primary.withValues(alpha: 0.6)
                  : widget.line
                  ? theme.dividerColor
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }
}

class _NoVault extends StatelessWidget {
  const _NoVault({required this.onOpen, this.error, this.onRetry});
  final VoidCallback onOpen;

  /// Why the last vault did not open (a file locked by the sync client,
  /// say) — shown with a way to try again, so it is not mistaken for
  /// "no vault chosen yet".
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'BloBnot',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (error != null) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(TablerIcons.refresh),
              label: Text(tr('Try again')),
            ),
            const SizedBox(height: 12),
          ] else
            Text(tr('Choose a folder to use as your vault.')),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onOpen,
            icon: const Icon(TablerIcons.folderOpen),
            label: Text(tr('Open vault…')),
          ),
        ],
      ),
    );
  }
}
