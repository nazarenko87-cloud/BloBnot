import 'dart:io';
import 'dart:typed_data';

import 'package:blobnot/models/note.dart';
import 'package:blobnot/services/export_service.dart';
import 'package:blobnot/services/pdf_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

pw.Font _font(String name) => pw.Font.ttf(
  ByteData.view(File('assets/fonts/$name').readAsBytesSync().buffer),
);

void main() {
  const sample = '''
---
status: draft
---
# Price list

Intro with **bold**, *italic*, `code`, ~~old~~ and a [link](https://x.y).

## Modules

- Mini 2
- [ ] call the supplier
- [x] send the invoice
  1. nested one
  2. nested two

> A quote

```
line one
line two
```

---

| Model | Price, € |
|---|--:|
| **Mini 2** | 0,38 |
| Мини 3 | 0,42 |
''';

  test('the formatting survives as PDF blocks', () {
    // The export cuts the fields block off first; so does this.
    final body = sample.substring(sample.indexOf('# Price'));
    final blocks = PdfMarkdown(accent: PdfColors.teal).convert(body);
    final types = blocks.map((b) => b.runtimeType.toString()).toList();
    // Headings, paragraphs, list rows, the quote, one row per code line,
    // the rule and the table — not one text line per source line.
    expect(types.where((t) => t == 'Divider'), hasLength(1));
    expect(
      blocks.whereType<pw.Padding>().where((p) => p.child is pw.Table),
      hasLength(1),
    );
    expect(blocks.whereType<pw.Container>().length, greaterThanOrEqualTo(3));
  });

  test('a long note with Cyrillic text renders to a multi-page PDF', () async {
    final body = StringBuffer(sample);
    for (var i = 0; i < 300; i++) {
      body.writeln(
        '\nАбзац номер $i: светодиодные модули SWP **Mini** и `код`.',
      );
    }
    final note = Note(
      path: '/v/Price list.md',
      title: 'Price list',
      body: body.toString(),
      modified: DateTime(2026),
    );
    final bytes = await ExportService.buildPdf(
      note,
      regular: _font('NotoSans-Regular.ttf'),
      bold: _font('NotoSans-Bold.ttf'),
    );
    final pdf = String.fromCharCodes(bytes.take(8));
    expect(pdf, startsWith('%PDF-'));
    expect(bytes.length, greaterThan(20000));
  });
}
