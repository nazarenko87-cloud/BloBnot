import 'dart:convert';
import 'dart:io';

import '../utils/line_reminders.dart';
import '../utils/properties.dart';

/// A single note backed by a `.md` file in the vault.
///
/// Immutable value type — mutations return new copies (see [copyWith]).
/// Derived values ([outgoingLinks], [tags], [checklistProgress], [wordCount],
/// [bodyLower]) are computed lazily and cached: the body never changes for a
/// given instance, so recomputing them on every rebuild would be wasted work.
class Note {
  final String path; // absolute file path
  final String title; // file name without .md
  final String body; // full markdown text
  final DateTime modified;

  Note({
    required this.path,
    required this.title,
    required this.body,
    required this.modified,
  });

  Note copyWith({
    String? path,
    String? title,
    String? body,
    DateTime? modified,
  }) {
    return Note(
      path: path ?? this.path,
      title: title ?? this.title,
      body: body ?? this.body,
      modified: modified ?? this.modified,
    );
  }

  int? _wordCount;
  int get wordCount => _wordCount ??= _countWords(body);

  /// Counted in place: splitting a long note into words made tens of
  /// thousands of strings only to count them.
  static int _countWords(String text) {
    var words = 0;
    var inWord = false;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      final space = c <= 0x20 || c == 0xA0 || c == 0x2028 || c == 0x2029;
      if (!space && !inWord) words++;
      inWord = !space;
    }
    return words;
  }

  /// Estimated reading time in minutes (>=1).
  int get readMinutes => (wordCount / 200).ceil().clamp(1, 9999);

  /// Lower-cased body, cached for search.
  String? _bodyLower;
  String get bodyLower => _bodyLower ??= body.toLowerCase();

  /// Lower-cased title, cached for search/sort.
  String? _titleLower;
  String get titleLower => _titleLower ??= title.toLowerCase();

  /// Size of the body as UTF-8, to tell a changed file from an unchanged one.
  late final int byteLength = utf8.encode(body).length;

  static final _linkPattern = RegExp(
    r'\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|[^\]]+)?\]\]',
  );

  /// Titles referenced via `[[wiki-links]]` in this note's body.
  Set<String>? _outgoingLinks;
  Set<String> get outgoingLinks => _outgoingLinks ??= _linkPattern
      .allMatches(body)
      .map((m) => m.group(1)!.trim())
      .where((s) => s.isNotEmpty)
      .toSet();

  /// [outgoingLinks] lower-cased, as links are matched.
  late final Set<String> linkKeys = {
    for (final l in outgoingLinks) l.toLowerCase(),
  };

  /// Times of the `{{remind:}}` tags in the body.
  late final List<DateTime> lineReminders = LineReminders.parseAll(body);

  /// One pass over the body: fenced blocks and `inline code` match too, but
  /// only to be stepped over — a `#` in there is code, not a tag. Group 1 is
  /// the tag.
  static final _tagPattern = RegExp(
    r'```[\s\S]*?(?:```|$)|`[^`\n]*`|(?:^|\s)#([\wЀ-ӿ-]+)',
  );

  /// `#fff`, `#00ff00`, `#00ff00cc`: colour codes, not tags.
  static final _hexColor = RegExp(
    r'^(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$',
    caseSensitive: false,
  );

  /// `#tags` present in the body (lower-cased, de-duplicated).
  List<String>? _tags;
  List<String> get tags => _tags ??= _tagPattern
      .allMatches(body)
      .map((m) => m.group(1)?.toLowerCase())
      .whereType<String>()
      .where((t) => !_hexColor.hasMatch(t))
      .toSet()
      .toList();

  static final _boxPattern = RegExp(r'^\s*[-*] \[( |x|X)\]', multiLine: true);

  /// Checklist completion 0..1, or null when the note has no checkboxes.
  bool _progressComputed = false;
  double? _checklistProgress;
  double? get checklistProgress {
    if (_progressComputed) return _checklistProgress;
    _progressComputed = true;
    final boxes = _boxPattern.allMatches(body).toList();
    if (boxes.isEmpty) return _checklistProgress = null;
    final done = boxes.where((m) => m.group(1)!.toLowerCase() == 'x').length;
    return _checklistProgress = done / boxes.length;
  }

  /// "3/5" for a note with a checklist, else null.
  late final String? checklistLabel = () {
    final boxes = _boxPattern.allMatches(body).toList();
    if (boxes.isEmpty) return null;
    final done = boxes.where((m) => m.group(1) != ' ').length;
    return '$done/${boxes.length}';
  }();

  /// Fields from the `---` block at the top of the note (see properties.dart).
  Map<String, String>? _properties;
  Map<String, String> get properties =>
      _properties ??= Map.unmodifiable(parseFrontMatter(body).properties);

  static String titleFromPath(String p) {
    final name = p.split(Platform.pathSeparator).last;
    return name.toLowerCase().endsWith('.md')
        ? name.substring(0, name.length - 3)
        : name;
  }
}
