import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../state/vault_controller.dart';
import '../utils/note_search.dart';
import 'note_list.dart' show noteStampLabel;
import 'theme.dart' show ShellStyle;
import 'tabler_icons.dart';

/// Search over the titles and texts of all notes (Ctrl+P). Arrow keys move
/// through the results, Enter opens one. Gives back the chosen note and the
/// words to look for inside it, when it was found by its text.
Future<({Note note, String? text})?> showSearchDialog(BuildContext context) =>
    showDialog<({Note note, String? text})>(
      context: context,
      builder: (_) => const _SearchDialog(),
    );

class _SearchDialog extends StatefulWidget {
  const _SearchDialog();

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  List<NoteHit> _hits = const [];
  int _at = 0;

  static const _rowHeight = 56.0;
  static const _shown = 60;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _search() {
    final controller = context.read<VaultController>();
    _hits = searchNotes(controller.notes, _query.text, limit: _shown);
    _at = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _move(int step) {
    if (_hits.isEmpty) return;
    setState(() => _at = (_at + step).clamp(0, _hits.length - 1));
    final top = _at * _rowHeight;
    final position = _scroll.position;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight >
        position.pixels + position.viewportDimension) {
      _scroll.jumpTo(top + _rowHeight - position.viewportDimension);
    }
  }

  void _open(NoteHit hit) =>
      Navigator.pop(context, (note: hit.note, text: hit.found));

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).extension<ShellStyle>()?.muted ??
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    return Dialog(
      alignment: const Alignment(0, -0.5),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 620,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  key: const Key('search-field'),
                  controller: _query,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: tr('Search titles and texts…'),
                    prefixIcon: const Icon(TablerIcons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(_search),
                  onSubmitted: (_) {
                    if (_hits.isNotEmpty) _open(_hits[_at]);
                  },
                ),
              ),
              if (_hits.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Text(
                    tr('Nothing found'),
                    style: TextStyle(color: muted),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: _rowHeight * 8),
                  child: ListView.builder(
                    controller: _scroll,
                    shrinkWrap: true,
                    itemExtent: _rowHeight,
                    itemCount: _hits.length,
                    itemBuilder: (context, i) => _row(context, i, muted),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr('↑ ↓ to choose  ·  Enter to open  ·  Esc to close'),
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int i, Color muted) {
    final hit = _hits[i];
    final theme = Theme.of(context);
    final controller = context.read<VaultController>();
    final folder = controller.projectOf(hit.note);
    final secret = controller.isSecret(hit.note.title);
    final small = TextStyle(fontSize: 12, color: muted);
    return Material(
      color: i == _at
          ? theme.extension<ShellStyle>()?.activeColor ??
                theme.colorScheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      child: InkWell(
        key: Key('search-hit-${hit.note.title}'),
        onTap: () => _open(hit),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      hit.note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      folder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    noteStampLabel(hit.note.modified, DateTime.now()),
                    style: small,
                  ),
                ],
              ),
              if (secret)
                Text(tr('🔒 Secret note'), style: small)
              else if (hit.before.isNotEmpty || hit.match.isNotEmpty)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: hit.before),
                      TextSpan(
                        text: hit.match,
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(text: hit.after),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
