/// Laying out one huge text field takes seconds on a note of several hundred
/// thousand characters, and it happens again on every keystroke. Such a note
/// is therefore edited one part at a time; the file always holds all of it.
library;

/// A note longer than this is split into parts in the editor.
const int kSectionAbove = 40000;

/// About how long one part is.
const int kSectionSize = 15000;

/// Characters `start`..`end` (exclusive) of a note, named after its first
/// heading or line of text.
typedef NoteSection = ({int start, int end, String title});

final _heading = RegExp(r'^#{1,6}\s+(.*)$');

/// The parts of [text] in order; together they are exactly [text]. Cuts are
/// made before a heading where one is near, else after a blank line, and
/// inside a table or a code block only when it alone is far too long.
List<NoteSection> splitSections(String text, {int size = kSectionSize}) {
  final parts = <NoteSection>[];
  var start = 0;
  String? heading;
  String? firstLine;
  var inFence = false;
  var afterBlank = false;

  void close(int end) {
    parts.add((start: start, end: end, title: heading ?? firstLine ?? '…'));
    start = end;
    heading = null;
    firstLine = null;
  }

  var at = 0;
  while (at < text.length) {
    final newline = text.indexOf('\n', at);
    final next = newline < 0 ? text.length : newline + 1;
    final line = text.substring(at, newline < 0 ? next : newline).trim();
    final isHeading =
        !inFence && line.startsWith('#') && _heading.hasMatch(line);
    final length = at - start;
    final cut =
        (isHeading && length >= size * 0.6) ||
        (!inFence && afterBlank && length >= size) ||
        length >= size * 2;
    if (cut) close(at);
    if (isHeading) heading ??= _name(_heading.firstMatch(line)!.group(1)!);
    if (line.isNotEmpty) firstLine ??= _name(line);
    if (line.startsWith('```')) inFence = !inFence;
    afterBlank = line.isEmpty;
    at = next;
  }
  if (start < text.length || parts.isEmpty) close(text.length);
  return parts;
}

String _name(String line) {
  final plain = line.replaceAll(RegExp(r'[*_`~]'), '').trim();
  return plain.length > 60 ? '${plain.substring(0, 60)}…' : plain;
}

/// Which of [parts] holds the character at [offset].
int sectionAt(List<NoteSection> parts, int offset) {
  for (var i = 0; i < parts.length; i++) {
    if (offset < parts[i].end) return i;
  }
  return parts.length - 1;
}
