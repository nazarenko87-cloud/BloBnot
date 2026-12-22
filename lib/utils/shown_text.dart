/// Where in [source] the character at [at] of [shown] — a paragraph as the
/// reader sees it, without its Markdown marks — comes from. Of several places
/// that read the same, the one nearest to [near]; null when there is none.
int? findShownText(String source, String shown, int at, int near) {
  bool gap(int i) => shown[i] == ' ' || shown[i] == '\n';
  var start = at;
  while (start > 0 && !gap(start - 1)) {
    start--;
  }
  var word = start;
  while (word < shown.length && !gap(word)) {
    word++;
  }
  final line = shown.indexOf('\n', start);
  final lineEnd = line < 0 ? shown.length : line;
  // Several words first: they single the place out. Marks between them
  // (bold, a link) keep them from matching; then the word alone will do.
  for (final end in {start + 30, start + 12, word}) {
    final wanted = shown
        .substring(start, end.clamp(start, lineEnd))
        .trimRight();
    if (wanted.length < 2) continue;
    int? best;
    for (
      var i = source.indexOf(wanted);
      i >= 0;
      i = source.indexOf(wanted, i + 1)
    ) {
      if (best == null || (i - near).abs() < (best - near).abs()) best = i;
    }
    if (best != null) {
      return best + (at - start).clamp(0, wanted.length);
    }
  }
  return null;
}
