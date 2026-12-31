import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/tr.dart';
import 'tabler_icons.dart';

/// A stretch of a note's Markdown: either a table or everything between
/// tables.
typedef MarkdownPart = ({bool isTable, String text});

final _tableRule = RegExp(r'^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');

/// Cuts [markdown] into tables and the text around them, so each table can
/// carry its own copy button. Only tables that start at the left edge are
/// cut out — one inside a list item stays with its list — and nothing inside
/// a code block counts. Joining the parts with '\n' gives back [markdown].
List<MarkdownPart> splitOutTables(String markdown) {
  final lines = markdown.split('\n');
  final parts = <MarkdownPart>[];
  final text = <String>[];
  var inFence = false;
  var i = 0;
  void flushText() {
    if (text.isEmpty) return;
    parts.add((isTable: false, text: text.join('\n')));
    text.clear();
  }

  while (i < lines.length) {
    final line = lines[i];
    if (line.trimLeft().startsWith('```')) inFence = !inFence;
    final startsTable =
        !inFence &&
        line.startsWith('|') &&
        i + 1 < lines.length &&
        _tableRule.hasMatch(lines[i + 1].trim());
    if (!startsTable) {
      text.add(line);
      i++;
      continue;
    }
    flushText();
    final rows = <String>[];
    while (i < lines.length && lines[i].startsWith('|')) {
      rows.add(lines[i]);
      i++;
    }
    parts.add((isTable: true, text: rows.join('\n')));
  }
  flushText();
  return parts;
}

/// The cells of one table row, `\|` kept as a literal bar.
List<String> _cells(String row) {
  var line = row.trim();
  if (line.startsWith('|')) line = line.substring(1);
  if (line.endsWith('|') && !line.endsWith(r'\|')) {
    line = line.substring(0, line.length - 1);
  }
  return line
      .replaceAll(r'\|', '\u0000')
      .split('|')
      .map((c) => c.replaceAll('\u0000', '|').trim())
      .toList();
}

/// Markdown marks dropped, so a cell pastes as the text it shows.
String _plain(String cell) => cell
    .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1)!)
    .replaceAllMapped(
      RegExp(r'\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]'),
      (m) => (m.group(2) ?? m.group(1))!,
    )
    .replaceAll(RegExp(r'\*\*|__|~~|`'), '')
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ');

/// A Markdown table as tab-separated rows: pasted into Excel or Google
/// Sheets it lands cell by cell. The |---| rule row is left out.
String tableToTsv(String table) => table
    .split('\n')
    .where((row) => row.trim().isNotEmpty && !_tableRule.hasMatch(row.trim()))
    .map((row) => _cells(row).map(_plain).join('\t'))
    .join('\n');

/// A table in the preview with a copy button in its corner on hover.
class TableBlock extends StatefulWidget {
  const TableBlock({super.key, required this.markdown, required this.child});

  /// The table's own Markdown, as written in the note.
  final String markdown;
  final Widget child;

  @override
  State<TableBlock> createState() => _TableBlockState();
}

class _TableBlockState extends State<TableBlock> {
  bool _hover = false;

  Future<void> _copy(String how) async {
    final text = how == 'tsv' ? tableToTsv(widget.markdown) : widget.markdown;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          how == 'tsv'
              ? tr('Table copied for Excel')
              : tr('Table copied as Markdown'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(
        children: [
          widget.child,
          Positioned(
            top: 2,
            right: 2,
            // Kept in the tree while hidden, so an open menu outlives the
            // hover that opened it.
            child: Visibility(
              visible: _hover,
              maintainState: true,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                shape: const CircleBorder(),
                elevation: 1,
                child: PopupMenuButton<String>(
                  key: const Key('copy-table'),
                  tooltip: tr('Copy table'),
                  icon: const Icon(TablerIcons.copy, size: 16),
                  onSelected: _copy,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'tsv',
                      child: Text(tr('Copy for Excel')),
                    ),
                    PopupMenuItem(
                      value: 'md',
                      child: Text(tr('Copy as Markdown')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
