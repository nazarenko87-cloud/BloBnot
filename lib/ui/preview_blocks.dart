import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/tr.dart';
import 'tabler_icons.dart';

/// A stretch of preview text that is drawn on its own: a fenced code block,
/// a `> [!NOTE]` callout, or the ordinary Markdown between them.
enum BlockKind { text, code, note, warning, important }

typedef PreviewBlock = ({BlockKind kind, String text});

final _calloutStart = RegExp(
  r'^>\s*\[!(NOTE|WARNING|IMPORTANT)\]\s*$',
  caseSensitive: false,
);

/// Cuts [markdown] into code blocks, callouts and the text around them.
/// Only blocks that start at the left edge are cut out — one inside a list
/// stays with its list. A [BlockKind.text] or [BlockKind.code] part keeps
/// its source lines; a callout's text is its body without the `>` marks and
/// the `[!…]` line.
List<PreviewBlock> splitPreviewBlocks(String markdown) {
  final lines = markdown.split('\n');
  final parts = <PreviewBlock>[];
  final text = <String>[];
  void flush() {
    if (text.isEmpty) return;
    parts.add((kind: BlockKind.text, text: text.join('\n')));
    text.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (line.startsWith('```')) {
      var end = i + 1;
      while (end < lines.length && !lines[end].startsWith('```')) {
        end++;
      }
      flush();
      if (end < lines.length) end++;
      parts.add((kind: BlockKind.code, text: lines.sublist(i, end).join('\n')));
      i = end;
      continue;
    }
    final callout = _calloutStart.firstMatch(line);
    if (callout != null) {
      flush();
      final body = <String>[];
      i++;
      while (i < lines.length && lines[i].startsWith('>')) {
        body.add(lines[i].replaceFirst(RegExp(r'^>\s?'), ''));
        i++;
      }
      parts.add((
        kind: BlockKind.values.byName(callout.group(1)!.toLowerCase()),
        text: body.join('\n'),
      ));
      continue;
    }
    text.add(line);
    i++;
  }
  flush();
  return parts;
}

/// The code of a fenced block, without its fence lines.
String codeOf(String block) {
  final lines = block.split('\n');
  final last = lines.length > 1 && lines.last.startsWith('```')
      ? lines.length - 1
      : lines.length;
  return lines.sublist(1, last).join('\n');
}

/// A code block in the preview with a copy button in its corner on hover.
class CodeBlock extends StatefulWidget {
  const CodeBlock({super.key, required this.code, required this.child});

  final String code;
  final Widget child;

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  bool _hover = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 2),
        content: Text(tr('Code copied')),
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
            top: 4,
            right: 4,
            child: Visibility(
              visible: _hover,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                shape: const CircleBorder(),
                elevation: 1,
                child: IconButton(
                  key: const Key('copy-code'),
                  tooltip: tr('Copy code'),
                  icon: const Icon(TablerIcons.copy, size: 16),
                  onPressed: _copy,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A `> [!NOTE]` / `[!WARNING]` / `[!IMPORTANT]` block: a coloured bar and a
/// light wash, with its name.
class Callout extends StatelessWidget {
  const Callout({super.key, required this.kind, required this.child});

  final BlockKind kind;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (color, icon, label) = switch (kind) {
      BlockKind.warning => (
        dark ? const Color(0xFFE99A18) : const Color(0xFF9A6200),
        TablerIcons.alertTriangle,
        tr('Warning'),
      ),
      BlockKind.important => (
        dark ? const Color(0xFFF08080) : const Color(0xFFC62F2F),
        TablerIcons.alertCircle,
        tr('Important'),
      ),
      _ => (
        Theme.of(context).colorScheme.primary,
        TablerIcons.infoCircle,
        tr('Note'),
      ),
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
