import '../models/note.dart';

/// A note that answers a search. When it was found by its text, [found] is
/// the text to look for in it, and [before] + [match] + [after] is the line
/// around the first place.
class NoteHit {
  const NoteHit(
    this.note, {
    this.found,
    this.before = '',
    this.match = '',
    this.after = '',
  });

  final Note note;
  final String? found;
  final String before;
  final String match;
  final String after;
}

/// Notes whose title or text holds every word of [query], titles first, the
/// rest by their last change. An empty query lists the notes changed last.
List<NoteHit> searchNotes(
  Iterable<Note> notes,
  String query, {
  int limit = 60,
}) {
  final phrase = query.trim().toLowerCase();
  final byDate = [...notes]..sort((a, b) => b.modified.compareTo(a.modified));
  if (phrase.isEmpty) {
    return [for (final n in byDate.take(limit)) NoteHit(n)];
  }
  final words = phrase.split(RegExp(r'\s+'));
  final starts = <NoteHit>[];
  final titles = <NoteHit>[];
  final texts = <NoteHit>[];
  for (final n in byDate) {
    if (words.every(n.titleLower.contains)) {
      (n.titleLower.startsWith(phrase) ? starts : titles).add(NoteHit(n));
    } else if (words.every(
      (w) => n.titleLower.contains(w) || n.bodyLower.contains(w),
    )) {
      texts.add(_inText(n, phrase, words));
    }
  }
  return [...starts, ...titles, ...texts].take(limit).toList();
}

NoteHit _inText(Note note, String phrase, List<String> words) {
  // The words side by side if they are, else the first one that is there.
  var found = phrase;
  var at = note.bodyLower.indexOf(phrase);
  for (final w in words) {
    if (at >= 0) break;
    found = w;
    at = note.bodyLower.indexOf(w);
  }
  final body = note.body;
  if (at < 0 || at + found.length > body.length) return NoteHit(note);
  const lead = 40;
  const tail = 120;
  final lineStart = at == 0 ? 0 : body.lastIndexOf('\n', at - 1) + 1;
  final newline = body.indexOf('\n', at);
  final lineEnd = newline < 0 ? body.length : newline;
  final from = at - lineStart > lead ? at - lead : lineStart;
  final end = at + found.length;
  final to = lineEnd - end > tail ? end + tail : lineEnd;
  return NoteHit(
    note,
    found: body.substring(at, end),
    before: '${from > lineStart ? '…' : ''}${body.substring(from, at)}',
    match: body.substring(at, end),
    after: to > end ? body.substring(end, to) : '',
  );
}
