import 'package:blobnot/models/note.dart';
import 'package:blobnot/utils/note_search.dart';
import 'package:blobnot/utils/note_sections.dart';
import 'package:blobnot/utils/preview_links.dart';
import 'package:blobnot/utils/shown_text.dart';
import 'package:flutter_test/flutter_test.dart';

Note _note(String title, String body, {int day = 1}) => Note(
  path: '/v/$title.md',
  title: title,
  body: body,
  modified: DateTime(2026, 1, day),
);

void main() {
  group('splitSections', () {
    test('the parts put together are the text, and start at headings', () {
      final text = [
        for (var i = 0; i < 40; i++) '# Part $i\n${'some words\n' * 100}',
      ].join();
      final parts = splitSections(text);
      expect(parts.length, greaterThan(2));
      expect(
        [for (final p in parts) text.substring(p.start, p.end)].join(),
        text,
      );
      for (final p in parts) {
        expect(text.substring(p.start), startsWith('# '));
      }
    });

    test('a code block is not cut at a # line', () {
      final text =
          '${'words here\n' * 1200}```\n# not a heading\n```\n${'more\n' * 2000}';
      for (final p in splitSections(text)) {
        final part = text.substring(p.start, p.end);
        expect('```'.allMatches(part).length.isEven, isTrue);
      }
    });

    test('sectionAt finds the part of an offset, the end included', () {
      final text = 'words here\n' * 6000;
      final parts = splitSections(text);
      expect(sectionAt(parts, 0), 0);
      expect(sectionAt(parts, parts[1].start), 1);
      expect(sectionAt(parts, text.length), parts.length - 1);
    });
  });

  group('linkifyPreview', () {
    test('wiki links become links; an alias is what is shown', () {
      expect(linkifyPreview('see [[Beta]]'), 'see [Beta](note:Beta)');
      expect(linkifyPreview('[[Два слова|тут]]'), startsWith('[тут](note:'));
    });

    test('code is left as it is written', () {
      const code = '`[[x]]` and\n```\n- [ ] no\n[[y]]\n```';
      expect(linkifyPreview(code), code);
    });
  });

  group('findShownText', () {
    test('finds a drawn paragraph behind its Markdown marks', () {
      const source = 'one\n\nThe **bold** word and [a link](x) in it';
      const shown = 'The bold word and a link in it';
      final at = findShownText(source, shown, shown.indexOf('word'), 0);
      expect(source.substring(at!), startsWith('word and'));
    });

    test('of equal places takes the nearest', () {
      const source = 'same text\nother\nsame text\n';
      expect(findShownText(source, 'same text', 0, 16), 16);
      expect(findShownText(source, 'same text', 0, 0), 0);
      expect(findShownText(source, 'absent', 0, 0), isNull);
    });
  });

  group('searchNotes', () {
    final notes = [
      _note('Prices', 'Strip S-TYPE costs 12', day: 1),
      _note('Old prices', 'nothing', day: 3),
      _note('Meeting', 'talked about\nprices of the strip', day: 2),
    ];

    test('titles come first, then texts with the line around the words', () {
      final hits = searchNotes(notes, 'prices');
      expect(
        [for (final h in hits) h.note.title],
        ['Prices', 'Old prices', 'Meeting'],
      );
      expect(hits.first.found, isNull);
      expect(hits.last.found, 'prices');
      expect(hits.last.after, ' of the strip');
    });

    test('every word must be there, in any order', () {
      final hits = searchNotes(notes, 'costs strip');
      expect(hits.single.note.title, 'Prices');
      expect(searchNotes(notes, 'strip absent'), isEmpty);
    });

    test('no words: the notes changed last', () {
      expect(searchNotes(notes, ' ').first.note.title, 'Old prices');
    });
  });

  test('words are counted, not the gaps between them', () {
    expect(_note('A', ' one  two\n\nthree ').wordCount, 3);
    expect(_note('A', ' \n ').wordCount, 0);
  });
}
