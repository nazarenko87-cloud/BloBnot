import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../state/vault_controller.dart';
import 'graph_layout.dart';
import 'tabler_icons.dart';

/// A node in the wiki-link graph.
class _Node extends GraphBody {
  _Node(this.title, this.pathByTitle);
  final String title;
  final String? pathByTitle;
  String? glyph;
}

class GraphView extends StatefulWidget {
  const GraphView({super.key, this.onHide});

  /// When set, a "hide graph" button is shown in the header (in-flow, next
  /// to the "Graph N · M" label — not floated over it).
  final VoidCallback? onHide;

  @override
  State<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends State<GraphView>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker((_) => _step());
  List<_Node> _nodes = [];
  List<(int, int)> _edges = [];
  String _signature = '';
  int? _dragging;

  /// The node under the pointer: its name always shows.
  int? _hovered;

  /// Bumped when the picture has to be drawn again.
  final _frame = ValueNotifier(0);

  /// Narrowest graph that shows the search field beside its label.
  static const _searchMinWidth = 320.0;

  /// Text typed into "Find in graph"; empty shows every node alike.
  final _search = TextEditingController();

  /// Below this total kinetic energy the layout is considered settled and the
  /// ticker is stopped, so an idle graph costs zero frames.
  static const _sleepEnergy = 0.05;

  void _wake() {
    _steps = 0;
    if (!_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Rebuild nodes/edges only when the link structure actually changes.
  /// Link targets are matched case-insensitively.
  void _rebuildIfNeeded(List<Note> notes) {
    final titles = notes.map((n) => n.title.toLowerCase()).toSet();
    final sig = StringBuffer();
    for (final n in notes) {
      sig.write(n.title);
      sig.write('>');
      sig.write(
        n.outgoingLinks
            .map((l) => l.toLowerCase())
            .where(titles.contains)
            .join(','),
      );
      sig.write(';');
    }
    if (sig.toString() == _signature) return;
    _signature = sig.toString();

    // Preserve positions of nodes that survive the rebuild so the layout
    // does not jump when only a link changes.
    final oldPos = {for (final n in _nodes) n.title: n.pos};
    final byTitle = {for (final n in notes) n.title: n.path};
    final nodes = <_Node>[];
    final index = <String, int>{};
    for (final n in notes) {
      index[n.title.toLowerCase()] = nodes.length;
      nodes.add(
        _Node(n.title, byTitle[n.title])
          ..pos =
              oldPos[n.title] ??
              GraphLayout.spiralStart(nodes.length, _paintCenter, _paintSize),
      );
    }
    final edges = <(int, int)>[];
    for (final n in notes) {
      final from = index[n.title.toLowerCase()]!;
      for (final link in n.outgoingLinks) {
        final to = index[link.toLowerCase()];
        if (to != null && to != from) edges.add((from, to));
      }
    }
    _nodes = nodes;
    _edges = edges;
    _hovered = null;
    _wake(); // re-settle the new layout
  }

  /// Steps since the layout was last woken; a layout that has not come to
  /// rest after this many is stopped where it is.
  int _steps = 0;
  static const _maxSteps = 900;

  void _step() {
    if (_nodes.isEmpty) {
      _ticker.stop();
      return;
    }
    final energy = GraphLayout.step(
      _nodes,
      _edges,
      center: _paintCenter,
      bounds: _paintSize,
      dragging: _dragging,
    );
    _steps++;
    // Only the picture moves; nothing around it is rebuilt.
    _frame.value++;
    // Stop animating once the layout has settled (dragging keeps it awake).
    if (_dragging == null && (energy < _sleepEnergy || _steps > _maxSteps)) {
      _ticker.stop();
    }
  }

  Offset _paintCenter = const Offset(150, 200);
  Size _paintSize = const Size(300, 400);

  /// Nodes whose title contains the search text, or null with no search.
  Set<int>? get _matches {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return null;
    return {
      for (var i = 0; i < _nodes.length; i++)
        if (_nodes[i].title.toLowerCase().contains(q)) i,
    };
  }

  void _openNode(VaultController controller, int index) {
    final path = _nodes[index].pathByTitle;
    if (path == null) return;
    for (final n in controller.notes) {
      if (n.path == path) {
        controller.select(n);
        return;
      }
    }
  }

  void _hover(int? index) {
    if (index != _hovered) setState(() => _hovered = index);
  }

  int? _hitTest(Offset local) {
    for (var i = _nodes.length - 1; i >= 0; i--) {
      if ((_nodes[i].pos - local).distance <= 16) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    final glyphByTitle = {
      for (final n in controller.notes) n.title: controller.glyphFor(n),
    };
    for (final node in _nodes) {
      node.glyph = glyphByTitle[node.title];
    }
    final accent = Theme.of(context).colorScheme.primary;
    final currentTitle = controller.current?.title;
    final matches = _matches;

    return LayoutBuilder(
      builder: (context, constraints) {
        _paintCenter = Offset(
          constraints.maxWidth / 2,
          // The canvas sits under the header line.
          constraints.maxHeight / 2 - 26,
        );
        _paintSize = Size(constraints.maxWidth, constraints.maxHeight - 52);
        _rebuildIfNeeded(controller.notes);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  // A narrow graph keeps the label alone; the search field
                  // shows once there is room for it beside the label.
                  if (constraints.maxWidth < _searchMinWidth)
                    Expanded(
                      child: Text(
                        '${tr('Graph')}  ${_nodes.length} · ${_edges.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    )
                  else ...[
                    Text(
                      '${tr('Graph')}  ${_nodes.length} · ${_edges.length}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 32,
                        child: CallbackShortcuts(
                          bindings: {
                            const SingleActivator(
                              LogicalKeyboardKey.escape,
                            ): () =>
                                setState(_search.clear),
                          },
                          child: TextField(
                            key: const Key('graph-search'),
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            // Keeps the focus after Enter, so the search can go
                            // on or be cleared with Esc.
                            onEditingComplete: () {},
                            // Enter opens the first note found.
                            onSubmitted: (_) {
                              final found = _matches;
                              if (found != null && found.isNotEmpty) {
                                _openNode(controller, found.first);
                              }
                            },
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: tr('Find in graph'),
                              prefixIcon: const Icon(
                                TablerIcons.search,
                                size: 16,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 30,
                              ),
                              suffixText: matches == null
                                  ? null
                                  : tr('{count} found', {
                                      'count': matches.length,
                                    }),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 6,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (widget.onHide != null)
                    IconButton(
                      tooltip: tr('Hide graph'),
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(TablerIcons.arrowsDiagonalMinimize2),
                      onPressed: widget.onHide,
                    ),
                ],
              ),
            ),
            Expanded(
              child: MouseRegion(
                onHover: (e) => _hover(_hitTest(e.localPosition)),
                onExit: (_) => _hover(null),
                child: GestureDetector(
                  onPanStart: (d) => setState(() {
                    _dragging = _hitTest(d.localPosition);
                    _wake();
                  }),
                  onPanUpdate: (d) {
                    if (_dragging != null) {
                      _nodes[_dragging!].pos = d.localPosition;
                      _nodes[_dragging!].vel = Offset.zero;
                      _frame.value++;
                    }
                  },
                  onPanEnd: (_) => setState(() {
                    _dragging = null;
                    _wake();
                  }),
                  onDoubleTapDown: (d) {
                    final hit = _hitTest(d.localPosition);
                    if (hit != null) {
                      setState(() {
                        _nodes[hit].pinned = !_nodes[hit].pinned;
                        _wake();
                      });
                    }
                  },
                  onTapUp: (d) {
                    final hit = _hitTest(d.localPosition);
                    if (hit != null) _openNode(controller, hit);
                  },
                  child: CustomPaint(
                    painter: _GraphPainter(
                      frame: _frame,
                      hovered: _hovered,
                      nodes: _nodes,
                      edges: _edges,
                      accent: accent,
                      surface: Theme.of(context).scaffoldBackgroundColor,
                      currentTitle: currentTitle,
                      matches: matches,
                      labelColor:
                          Theme.of(context).textTheme.bodySmall?.color ??
                          Colors.grey,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Amber ring for regular nodes (original v1.0 neon-ring style).
const _kNodeRing = Color(0xFFE0A34F);

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required ValueNotifier<int> frame,
    required this.hovered,
    required this.nodes,
    required this.edges,
    required this.accent,
    required this.surface,
    required this.currentTitle,
    required this.matches,
    required this.labelColor,
  }) : super(repaint: frame);

  final int? hovered;
  final List<_Node> nodes;
  final List<(int, int)> edges;
  final Color accent;
  final Color surface;
  final String? currentTitle;

  /// Search hits: drawn bold in the accent, every other node faded. Null
  /// when nothing is searched.
  final Set<int>? matches;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Soft glow underlay + crisp line so connections read clearly.
    final edgeGlow = Paint()
      ..color = accent.withValues(alpha: 0.2)
      ..strokeWidth = 3
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    final edgePaint = Paint()
      ..color = accent.withValues(alpha: 0.55)
      ..strokeWidth = 1.4;
    for (final (from, to) in edges) {
      canvas.drawLine(nodes[from].pos, nodes[to].pos, edgeGlow);
      canvas.drawLine(nodes[from].pos, nodes[to].pos, edgePaint);
    }
    for (final (i, node) in nodes.indexed) {
      final isCurrent = node.title == currentTitle;
      final hit = matches?.contains(i) ?? false;
      final faded = matches != null && !hit;
      final ring = (isCurrent || hit ? accent : _kNodeRing).withValues(
        alpha: faded ? 0.25 : 1,
      );
      final r = isCurrent || hit ? 15.0 : 12.0;

      // Outlined ring node with the letter/glyph inside (original style).
      final glow = Paint()
        ..color = ring.withValues(alpha: node.pinned ? 0.55 : 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawCircle(node.pos, r + 2, glow);
      canvas.drawCircle(node.pos, r, Paint()..color = surface);
      canvas.drawCircle(
        node.pos,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isCurrent ? 2.4 : 1.8
          ..color = ring,
      );

      final inner =
          node.glyph ??
          (node.title.isEmpty
              ? '?'
              : node.title.characters.first.toUpperCase());
      final gp = _text(
        inner,
        TextStyle(
          fontSize: node.glyph != null ? r : r * 0.9,
          fontWeight: FontWeight.w700,
          color: node.glyph != null ? null : ring,
        ),
      );
      gp.paint(canvas, node.pos - Offset(gp.width / 2, gp.height / 2));
    }
    _paintNames(canvas, size);
  }

  /// Names after all the circles, the important ones first. A name that
  /// would cover another one moves above or beside its circle; where there is
  /// no room at all it is left out and shows under the pointer.
  void _paintNames(Canvas canvas, Size size) {
    bool first(int i) =>
        i == hovered ||
        nodes[i].title == currentTitle ||
        (matches?.contains(i) ?? false);
    final order = [
      for (var i = 0; i < nodes.length; i++)
        if (first(i)) i,
      for (var i = 0; i < nodes.length; i++)
        if (!first(i)) i,
    ];
    final taken = <Rect>[];
    final circles = [
      for (final n in nodes) Rect.fromCircle(center: n.pos, radius: 12),
    ];
    for (final i in order) {
      final node = nodes[i];
      final hit = matches?.contains(i) ?? false;
      final faded = matches != null && !hit && i != hovered;
      final name = _text(
        node.title,
        TextStyle(
          fontSize: 11,
          fontWeight: hit || i == hovered ? FontWeight.w700 : null,
          color: labelColor.withValues(alpha: faded ? 0.3 : 1),
        ),
      );
      final r = node.title == currentTitle || hit ? 15.0 : 12.0;
      final w = name.width;
      final h = name.height;
      final places = [
        Offset(-w / 2, r + 4),
        Offset(-w / 2, -r - 4 - h),
        Offset(r + 5, -h / 2),
        Offset(-r - 5 - w, -h / 2),
      ];
      Rect? spot;
      for (final place in places) {
        final rect = _within(size, (node.pos + place) & name.size);
        if (taken.any(rect.overlaps)) continue;
        if (circles.indexed.any((c) => c.$1 != i && rect.overlaps(c.$2))) {
          continue;
        }
        spot = rect;
        break;
      }
      if (spot == null) {
        if (!first(i)) continue;
        spot = _within(size, (node.pos + places.first) & name.size);
      }
      taken.add(spot);
      // The important names show even where there is no room: on a ground
      // of their own, so the circles do not run through the letters.
      if (first(i)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(spot.inflate(3), const Radius.circular(4)),
          Paint()..color = surface,
        );
      }
      name.paint(canvas, spot.topLeft);
    }
  }

  /// [name] moved sideways so that it is not cut off at the edge.
  static Rect _within(Size size, Rect name) {
    final room = size.width - name.width - 4;
    if (room < 4) return name;
    return name.shift(Offset(name.left.clamp(4, room) - name.left, 0));
  }

  /// Laid-out texts by content and style: the same names are drawn on every
  /// frame while the graph settles.
  static final _texts = <(String, TextStyle), TextPainter>{};

  static TextPainter _text(String text, TextStyle style) {
    if (_texts.length > 2000) _texts.clear();
    return _texts[(text, style)] ??= TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 120);
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) => true;
}
