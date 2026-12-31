import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/dates.dart';
import '../l10n/tr.dart';
import '../state/vault_controller.dart';
import '../utils/hot_tasks.dart';
import 'inline_editor.dart';
import 'theme.dart';
import 'tabler_icons.dart';

/// Short running to-dos: an "In progress" column and a "Done" column.
/// Tapping a task strikes it through, stamps the time and moves it to Done;
/// tapping a done task brings it back.
class HotTasksView extends StatefulWidget {
  const HotTasksView({super.key, this.card});

  /// Wraps each panel (desktop passes the shell's floating card).
  final Widget Function(Widget child)? card;

  @override
  State<HotTasksView> createState() => _HotTasksViewState();
}

class _HotTasksViewState extends State<HotTasksView> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Widget _card(Widget child) => widget.card?.call(child) ?? child;

  Future<void> _add() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    _inputFocus.requestFocus();
    await runHotAction(
      context,
      context.read<VaultController>().addHotTask(text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    final open = controller.hotInProgress;
    final done = controller.hotDone;
    final narrow = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
    final gap = narrow ? 8.0 : kShellGap;

    final inProgress = _Column(
      title: tr('In progress'),
      dot: kHotColor,
      count: open.length,
      showTitle: !narrow,
      child: _InProgressList(tasks: open),
    );
    final doneColumn = _Column(
      title: tr('Done'),
      dot: kTagGreen,
      count: done.length,
      showTitle: !narrow,
      footer: const _ArchiveFooter(),
      child: _DoneList(tasks: done, highlightId: controller.lastCompletedHotId),
    );

    final header = _card(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // On a phone the app bar already carries the title.
            if (!narrow)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    TablerIcons.flameFilled,
                    color: kHotColor,
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    tr('Hot tasks'),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: hotInk(Theme.of(context)),
                    ),
                  ),
                ],
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: TextField(
                key: const Key('hot-input'),
                controller: _input,
                focusNode: _inputFocus,
                maxLength: 200,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: InputDecoration(
                  hintText: tr('New task — what needs doing?'),
                  counterText: '',
                  isDense: true,
                  prefixIcon: const Icon(TablerIcons.checklist, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: kHotColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: kHotColor, width: 2),
                  ),
                  suffixIcon: IconButton(
                    tooltip: tr('Add task (Enter)'),
                    icon: const Icon(TablerIcons.arrowUp, color: kHotColor),
                    onPressed: _add,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final error = controller.hotError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (error != null)
          Padding(
            padding: EdgeInsets.only(top: gap),
            child: Material(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(error),
              ),
            ),
          ),
        SizedBox(height: gap),
        Expanded(
          child: narrow
              ? DefaultTabController(
                  length: 2,
                  child: Column(
                    children: [
                      _card(
                        TabBar(
                          tabs: [
                            Tab(
                              text: tr('In progress · {count}', {
                                'count': open.length,
                              }),
                            ),
                            Tab(
                              text: tr('Done · {count}', {
                                'count': done.length,
                              }),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: gap),
                      Expanded(
                        child: TabBarView(
                          children: [_card(inProgress), _card(doneColumn)],
                        ),
                      ),
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 23, child: _card(inProgress)),
                    SizedBox(width: gap),
                    Expanded(flex: 20, child: _card(doneColumn)),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Awaits a hot-task change and reports a failed save instead of losing it
/// silently.
Future<void> runHotAction(BuildContext context, Future<void> action) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action;
  } on Exception catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(tr('Could not save hot tasks: {error}', {'error': e})),
      ),
    );
  }
}

/// Right-click (or long-press on a touch screen) menu for a task: edit its
/// text in place, or delete it. [at] is the pointer position; without one
/// the menu opens over the task itself. [onEdit] switches the row into its
/// inline editor.
Future<void> showHotTaskMenu(
  BuildContext context,
  HotTask task,
  Offset? at, {
  required VoidCallback onEdit,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  final box = context.findRenderObject() as RenderBox?;
  if (overlay == null || box == null) return;
  final origin =
      at ?? box.localToGlobal(box.size.center(Offset.zero), ancestor: overlay);
  final position = RelativeRect.fromRect(
    origin & const Size(1, 1),
    Offset.zero & overlay.size,
  );
  final controller = context.read<VaultController>();
  final choice = await showMenu<String>(
    context: context,
    position: position,
    items: [
      PopupMenuItem(
        value: 'edit',
        child: Row(
          children: [
            Icon(TablerIcons.pencil, size: 18, color: kHotColor),
            const SizedBox(width: 10),
            Text(tr('Edit task')),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            Icon(TablerIcons.trash, size: 18),
            SizedBox(width: 10),
            Text(tr('Delete task')),
          ],
        ),
      ),
    ],
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'delete') {
    await runHotAction(context, controller.deleteHotTask(task.id));
    return;
  }
  onEdit();
}

class _Column extends StatelessWidget {
  const _Column({
    required this.title,
    required this.dot,
    required this.count,
    required this.child,
    required this.showTitle,
    this.footer,
  });

  final String title;
  final Color dot;
  final int count;
  final Widget child;
  final bool showTitle;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Text(
                  title.toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
                const Spacer(),
                Text(
                  '$count',
                  key: Key('hot-count-$title'),
                  style: TextStyle(color: muted, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        Expanded(child: child),
        ?footer,
      ],
    );
  }
}

class _InProgressList extends StatelessWidget {
  const _InProgressList({required this.tasks});

  final List<HotTask> tasks;

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) {
      return _Empty(tr('All done. Add a new task above.'));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      children: [
        for (final t in tasks) _InProgressTile(key: ValueKey(t.id), task: t),
      ],
    );
  }
}

class _InProgressTile extends StatefulWidget {
  const _InProgressTile({super.key, required this.task});

  final HotTask task;

  @override
  State<_InProgressTile> createState() => _InProgressTileState();
}

class _InProgressTileState extends State<_InProgressTile> {
  bool _completing = false;
  bool _hover = false;
  bool _editing = false;

  void _startEditing() => setState(() => _editing = true);

  void _finishEditing(String? text) {
    setState(() => _editing = false);
    if (text == null) return;
    runHotAction(
      context,
      context.read<VaultController>().editHotTask(widget.task.id, text),
    );
  }

  Future<void> _complete() async {
    if (_completing || _editing) return;
    setState(() => _completing = true);
    final instant = MediaQuery.of(context).disableAnimations;
    final controller = context.read<VaultController>();
    // Let the strike-through play before the task leaves the column.
    await Future<void>.delayed(Duration(milliseconds: instant ? 0 : 450));
    if (!mounted) return;
    await runHotAction(context, controller.completeHotTask(widget.task.id));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final instant = MediaQuery.of(context).disableAnimations;
    final duration = Duration(milliseconds: instant ? 0 : 320);
    final created = widget.task.created;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _editing ? null : _complete,
          onSecondaryTapDown: _editing
              ? null
              : (d) => showHotTaskMenu(
                  context,
                  widget.task,
                  d.globalPosition,
                  onEdit: _startEditing,
                ),
          onLongPress: _editing
              ? null
              : () => showHotTaskMenu(
                  context,
                  widget.task,
                  null,
                  onEdit: _startEditing,
                ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: duration,
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 7),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _completing ? kTagGreen : Colors.transparent,
                    border: Border.all(
                      color: _completing ? kTagGreen : kHotColor,
                      width: 2,
                    ),
                  ),
                  child: _completing
                      ? const Icon(
                          TablerIcons.check,
                          size: 14,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _editing
                      ? Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: InlineTextEditor(
                            initial: widget.task.text,
                            style: const TextStyle(fontSize: 15),
                            onDone: _finishEditing,
                          ),
                        )
                      : TweenAnimationBuilder<double>(
                          tween: Tween(end: _completing ? 1 : 0),
                          duration: duration,
                          builder: (context, t, _) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              widget.task.text,
                              style: TextStyle(
                                fontSize: 15,
                                color: Color.lerp(scheme.onSurface, muted, t),
                                decoration: t > 0
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: muted.withValues(alpha: t),
                                decorationThickness: 2,
                              ),
                            ),
                          ),
                        ),
                ),
                if (created != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 8),
                    child: Text(
                      hotAddedLabel(created, DateTime.now()),
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ),
                // Hover-only on desktop, but a hidden button must not stay
                // clickable; touch screens have no hover, so show it there.
                Visibility(
                  visible:
                      !_completing &&
                      !_editing &&
                      (_hover ||
                          MediaQuery.sizeOf(context).width < kMobileBreakpoint),
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: IconButton(
                    tooltip: tr('Delete task'),
                    iconSize: 18,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(32, 32),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    color: muted,
                    icon: const Icon(TablerIcons.x),
                    onPressed: _completing
                        ? null
                        : () => runHotAction(
                            context,
                            context.read<VaultController>().deleteHotTask(
                              widget.task.id,
                            ),
                          ),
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

class _DoneList extends StatelessWidget {
  const _DoneList({required this.tasks, required this.highlightId});

  final List<HotTask> tasks;
  final int? highlightId;

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) return _Empty(tr('Nothing done yet.'));
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.6);
    final now = DateTime.now();
    final children = <Widget>[];
    String? lastDay;
    for (final t in tasks) {
      final day = dayLabel(t.done!, now);
      if (day != lastDay) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Text(
              day,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
          ),
        );
        lastDay = day;
      }
      children.add(
        _DoneTile(key: ValueKey(t.id), task: t, highlight: t.id == highlightId),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      children: children,
    );
  }
}

class _DoneTile extends StatefulWidget {
  const _DoneTile({super.key, required this.task, required this.highlight});

  final HotTask task;
  final bool highlight;

  @override
  State<_DoneTile> createState() => _DoneTileState();
}

class _DoneTileState extends State<_DoneTile> {
  bool _editing = false;

  void _startEditing() => setState(() => _editing = true);

  void _finishEditing(String? text) {
    setState(() => _editing = false);
    if (text == null) return;
    runHotAction(
      context,
      context.read<VaultController>().editHotTask(widget.task.id, text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // The green of the check mark is too light for the small time beside it.
    final doneInk = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFA6D58A)
        : const Color(0xFF3F6B2A);
    final instant = MediaQuery.of(context).disableAnimations;
    final done = task.done!;
    final created = task.created;
    final time = clockTime(done);
    return TweenAnimationBuilder<double>(
      // Plays once, when the just-completed task arrives.
      tween: Tween(begin: widget.highlight && !instant ? 1 : 0, end: 0),
      duration: const Duration(milliseconds: 1200),
      builder: (context, glow, child) => Material(
        color: kTagGreen.withValues(alpha: 0.18 * glow),
        borderRadius: BorderRadius.circular(10),
        child: child,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _editing
            ? null
            : () => runHotAction(
                context,
                context.read<VaultController>().reopenHotTask(task.id),
              ),
        onSecondaryTapDown: _editing
            ? null
            : (d) => showHotTaskMenu(
                context,
                task,
                d.globalPosition,
                onEdit: _startEditing,
              ),
        onLongPress: _editing
            ? null
            : () => showHotTaskMenu(context, task, null, onEdit: _startEditing),
        child: Tooltip(
          message: tr('Back to in progress'),
          waitDuration: const Duration(milliseconds: 600),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: kTagGreen,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    TablerIcons.check,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _editing
                      ? InlineTextEditor(
                          initial: task.text,
                          style: const TextStyle(fontSize: 14),
                          onDone: _finishEditing,
                        )
                      : Text(
                          task.text,
                          style: TextStyle(
                            fontSize: 14,
                            color: muted,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: muted,
                          ),
                        ),
                ),
                if (created != null && !_editing)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      tr('added {date}', {
                        'date': hotAddedLabel(created, DateTime.now()),
                      }),
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: kTagGreen.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    time,
                    style: TextStyle(
                      fontSize: 12,
                      color: doneInk,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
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

class _ArchiveFooter extends StatelessWidget {
  const _ArchiveFooter();

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.6);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Icon(TablerIcons.package, size: 16, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Done tasks move to the archive after 30 days'),
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
          TextButton(
            onPressed: () => _showArchive(context),
            child: Text(tr('Archive')),
          ),
        ],
      ),
    );
  }

  Future<void> _showArchive(BuildContext context) {
    final load = context.read<VaultController>().loadHotArchive();
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Hot tasks archive')),
        content: SizedBox(
          width: 420,
          height: 380,
          child: FutureBuilder<List<HotTask>>(
            future: load,
            builder: (context, snap) {
              if (snap.hasError) {
                return Text(
                  tr('Could not read the archive: {error}', {
                    'error': snap.error,
                  }),
                );
              }
              final tasks = snap.data;
              if (tasks == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (tasks.isEmpty) {
                return _Empty(tr('Nothing archived yet.'));
              }
              return ListView(
                children: [
                  for (final t in tasks)
                    ListTile(
                      dense: true,
                      leading: const Icon(
                        TablerIcons.circleCheckFilled,
                        color: kTagGreen,
                        size: 18,
                      ),
                      title: Text(t.text),
                      trailing: Text(formatHotStamp(t.done!)),
                    ),
                ],
              );
            },
          ),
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

class _Empty extends StatelessWidget {
  const _Empty(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

/// When a task was added, short: "09:15" today, "Yesterday 18:40", else
/// "Sep 18 11:05".
String hotAddedLabel(DateTime added, DateTime now) {
  // Always the date too — "09:15" alone is ambiguous once a list spans days.
  // The year only appears when it is not the current one.
  final year = added.year == now.year ? '' : ' ${added.year}';
  return '${shortDate(added)}$year, ${clockTime(added)}';
}

/// "Today", "Yesterday", else e.g. "Thu, Sep 18".
String dayLabel(DateTime d, DateTime now) {
  // UTC calendar days: local midnights across a DST change are 23 or 25 hours
  // apart, which would make inDays round the wrong way.
  final day = DateTime.utc(d.year, d.month, d.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Yesterday');
  return '${weekdayNames[d.weekday - 1]}, ${shortDate(d)}';
}

/// Rail/drawer badge with the number of tasks in progress.
class HotBadge extends StatelessWidget {
  const HotBadge({super.key, required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: kHotDeep,
      textColor: Colors.white,
      label: Text('$count'),
      child: child,
    );
  }
}

/// The number of open tasks beside their name, where a badge over the flame
/// would cover the flame itself.
class HotCount extends StatelessWidget {
  const HotCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 20),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: kHotDeep,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      '$count',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}
