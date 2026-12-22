import '../services/attachment_store.dart';
import 'editor_ops.dart';
import 'line_reminders.dart';

/// Inline code (matched only to be stepped over), a wiki link (its title and
/// alias) or a line reminder (its time).
final _token = RegExp(
  r'(`+)[^`\n][^\n]*?\1(?!`)'
  r'|\[\[([^\]|#\n]+)(?:#[^\]|\n]+)?(?:\|([^\]\n]+))?\]\]'
  r'|\{\{remind:([^}\n]+)\}\}',
);

/// [body] with checkboxes, `[[links]]` and `{{remind:}}` tags written as
/// ordinary Markdown links the preview can answer to: `checkbox:<line>`,
/// `note:<title>` and `linereminder:`. Code is left alone, and the number of
/// lines stays the same.
String linkifyPreview(String body) {
  final lines = body.split('\n');
  var inFence = false;
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    line = Checklist.linkifyLine(line, i);
    if (line.contains('[[') || line.contains('{{')) {
      line = line.replaceAllMapped(_token, (m) => _link(m as RegExpMatch));
    }
    lines[i] = line;
  }
  return lines.join('\n');
}

String _link(RegExpMatch m) {
  final title = m.group(2)?.trim();
  if (title != null) {
    final shown = (m.group(3) ?? title).trim().replaceAllMapped(
      RegExp(r'[\\*_`~\[\]]'),
      (c) => '\\${c.group(0)}',
    );
    return '[$shown](note:${AttachmentStore.encodeName(title)})';
  }
  final when = DateTime.tryParse(m.group(4)?.trim() ?? '');
  if (when == null) return m.group(0)!;
  return '[${LineReminders.chip(when)}](linereminder:)';
}
