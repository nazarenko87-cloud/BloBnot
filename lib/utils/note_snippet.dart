import '../models/note.dart';
import 'properties.dart' show stripFrontMatter;

final _tableRule = RegExp(r'^\|?[\s:|-]+\|?$');
final _rule = RegExp(r'^(-{3,}|\*{3,}|_{3,})$');
final _heading = RegExp(r'^#{1,6}\s');
final _box = RegExp(r'^[-*+]\s+\[([ xX])\]\s+');

/// Longest line shown under a title.
const _maxLine = 140;

/// Lines kept for a card; it shows fewer, depending on its width.
const _cardLines = 8;

/// The first line a reader would see in [note]: no front matter, no title
/// heading, Markdown marks stripped, at most ~140 characters.
///
/// Asked for on every build of a list, so remembered with the note.
String firstLineOf(Note note) =>
    _firstLines[note] ??= _plainLines(note).firstOrNull ?? '';

final _firstLines = Expando<String>();

/// The start of [note] as plain text for a card, checklist items with their
/// boxes. Remembered with the note, like [firstLineOf].
String cardTextOf(Note note) => _cardTexts[note] ??= _plainLines(
  note,
  boxes: true,
).take(_cardLines).join('\n');

final _cardTexts = Expando<String>();

/// The lines of [note] without Markdown marks and blanks. Lazy: a long note
/// has the answer at its top.
Iterable<String> _plainLines(Note note, {bool boxes = false}) sync* {
  final text = stripFrontMatter(note.body);
  var isFirst = true;
  for (var at = 0; at < text.length;) {
    final end = text.indexOf('\n', at);
    final line = text.substring(at, end < 0 ? text.length : end).trim();
    at = end < 0 ? text.length : end + 1;
    if (line == '# ${note.title}') continue;
    var plain = _plain(line);
    if (plain.isEmpty) continue;
    if (isFirst) {
      plain = _withoutTitle(plain, note.title);
      if (plain.isEmpty) continue;
    }
    isFirst = false;
    if (plain.length > _maxLine) plain = '${plain.substring(0, _maxLine)}…';
    final box = boxes ? _box.firstMatch(line)?.group(1) : null;
    yield box == null ? plain : '${box == ' ' ? '☐' : '☑'} $plain';
  }
}

/// One trimmed line without its marks; empty when nothing is left to read.
String _plain(String source) {
  var line = source;
  if (line.isEmpty || line.startsWith('```') || _rule.hasMatch(line)) return '';
  // A table row reads as its cells; the |---| row under the header is skipped.
  if (line.startsWith('|')) {
    if (_tableRule.hasMatch(line)) return '';
    line = line
        .split('|')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .join(' · ');
  }
  return line
      .replaceFirst(_heading, '')
      .replaceFirst(RegExp(r'^([-*+]\s+(\[[ xX]\]\s+)?|\d+\.\s+|>\s*)'), '')
      .replaceFirst(RegExp(r'^\[!(NOTE|WARNING|IMPORTANT)\]\s*'), '')
      .replaceAllMapped(
        RegExp(r'\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]'),
        (m) => (m.group(2) ?? m.group(1))!,
      )
      .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'[*_`~]|\{\{remind:[^}]*\}\}'), '')
      .trim();
}

/// "Claude улучшения" under the title "Claude": skip the repeated name
/// ("_Карта блокнота" repeats as "Карта блокнота").
String _withoutTitle(String plain, String title) {
  final name = title.replaceFirst(RegExp(r'^[_\s]+'), '');
  final after = plain.length > name.length ? plain[name.length] : ' ';
  if (name.isEmpty ||
      !plain.toLowerCase().startsWith(name.toLowerCase()) ||
      RegExp(r'[\wЀ-ӿ]').hasMatch(after)) {
    return plain;
  }
  return plain
      .substring(name.length)
      .replaceFirst(RegExp(r'^[\s—–:\-·.,]+'), '');
}
