import 'package:blobnot/ui/preview_selection.dart';
import 'package:blobnot/ui/preview_tables.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a short note stays one piece', () {
    expect(splitMarkdownForPreview('# A\n\ntext', size: 100), ['# A\n\ntext']);
  });

  test('long text is cut at blank lines and nothing is lost', () {
    final text = List.generate(
      50,
      (i) => 'Paragraph $i ${'x' * 40}',
    ).join('\n\n');
    final pieces = splitMarkdownForPreview(text, size: 300);
    expect(pieces.length, greaterThan(3));
    // Every cut drops exactly one blank line; joining back restores it.
    expect(pieces.join('\n\n'), text);
    for (final p in pieces) {
      expect(p.startsWith('Paragraph'), isTrue, reason: p);
    }
  });

  test('never cuts inside a code block', () {
    final fence = '```\n${List.filled(20, 'line\n\n').join()}```';
    final text = '${'a' * 50}\n\n$fence\n\nafter';
    final pieces = splitMarkdownForPreview(text, size: 10);
    final withFence = pieces.firstWhere((p) => p.contains('```'));
    expect('```'.allMatches(withFence).length, 2);
    expect(pieces.join('\n\n'), text);
  });

  test('a table stays in one piece', () {
    final table = [
      '| A | B |',
      '|---|---|',
      for (var i = 0; i < 30; i++) '| $i | x |',
    ].join('\n');
    final text = '${'a' * 50}\n\n$table\n\nafter';
    final pieces = splitMarkdownForPreview(text, size: 10);
    expect(pieces.where((p) => p.contains('|---|')).single, table);
  });

  group('tables in the preview', () {
    const note =
        'Intro\n\n| Model | Price |\n|---|--:|\n| **Mini 2** | 0,38 |\n'
        r'| [[Mini 1\|M1]] | a \| b |'
        '\n\nAfter\n\n```\n| not | a |\n|---|---|\n```\n'
        '1. item\n\n   | In | List |\n   |---|---|\n   | x | y |\n';

    test('top-level tables are cut out; code and list tables stay', () {
      final parts = splitOutTables(note);
      expect(parts.where((p) => p.isTable).length, 1);
      expect(parts.firstWhere((p) => p.isTable).text, startsWith('| Model'));
      expect(parts.map((p) => p.text).join('\n'), note);
    });

    test('a table copies for Excel as tab-separated plain text', () {
      final table = splitOutTables(note).firstWhere((p) => p.isTable).text;
      expect(tableToTsv(table), 'Model\tPrice\nMini 2\t0,38\nM1\ta | b');
    });
  });
}
