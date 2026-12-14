import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/note.dart';
import '../utils/properties.dart';
import 'app_paths.dart';
import 'pdf_markdown.dart';

/// Exports notes to the downloads folder as .html or .pdf. Returns the
/// written path.
class ExportService {
  static String _safeName(String title) =>
      title.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');

  static Future<String> _uniquePath(String title, String ext) async {
    final downloads = await AppPaths.downloads();
    var path = p.join(downloads, '${_safeName(title)}.$ext');
    var i = 1;
    while (await File(path).exists()) {
      path = p.join(downloads, '${_safeName(title)} ($i).$ext');
      i++;
    }
    return path;
  }

  /// Markdown → standalone HTML file (wiki-links rendered as bold text).
  static Future<String> toHtml(Note note) async {
    final body = md.markdownToHtml(
      _nameCallouts(_resolveWikiLinks(note.body)),
      extensionSet: md.ExtensionSet.gitHubFlavored,
    );
    final html =
        '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>${note.title}</title>
<style>
  body { font-family: 'Segoe UI', sans-serif; max-width: 760px;
         margin: 2rem auto; padding: 0 1rem; line-height: 1.6;
         color: #222; }
  h1, h2, h3 { color: #0b5560; }
  code { background: #f0f0f0; padding: 2px 4px; border-radius: 3px; }
  table { border-collapse: collapse; }
  td, th { border: 1px solid #ccc; padding: 4px 10px; }
  input[type=checkbox] { transform: scale(1.1); margin-right: 6px; }
</style>
</head>
<body>
$body
</body>
</html>
''';
    final path = await _uniquePath(note.title, 'html');
    await File(path).writeAsString(html);
    return path;
  }

  /// Markdown → PDF that keeps the note's formatting (see [PdfMarkdown]),
  /// with embedded NotoSans (Cyrillic-safe). The fields block at the top is
  /// shown as "name: value" lines under the title.
  static Future<String> toPdf(Note note) async {
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'),
    );
    final bytes = await buildPdf(note, regular: regular, bold: bold);
    final path = await _uniquePath(note.title, 'pdf');
    await File(path).writeAsBytes(bytes);
    return path;
  }

  /// The PDF itself, fonts given — split from [toPdf] so tests need no
  /// asset bundle and no downloads folder.
  static Future<List<int>> buildPdf(
    Note note, {
    required pw.Font regular,
    required pw.Font bold,
  }) async {
    final front = parseFrontMatter(note.body);
    var body = _nameCallouts(_resolveWikiLinks(stripFrontMatter(note.body)));
    // The title heading the note starts with is already the PDF's title.
    body = body.replaceFirst(
      RegExp(r'^\s*#\s+' + RegExp.escape(note.title) + r'[ \t]*(\r?\n|$)'),
      '',
    );
    final blocks = PdfMarkdown(
      accent: const PdfColor.fromInt(0xFF0B5560),
    ).convert(body);
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(48, 44, 48, 44),
        // No italic face with Cyrillic ships with the app: italic text uses the
        // upright faces, readable, where the built-in fallback (Helvetica)
        // has no Cyrillic at all.
        theme: pw.ThemeData.withFont(
          base: regular,
          bold: bold,
          italic: regular,
          boldItalic: bold,
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            '${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (context) => [
          pw.Text(
            note.title,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          if (front.properties.isNotEmpty) ...[
            pw.SizedBox(height: 4),
            for (final e in front.properties.entries)
              pw.Text(
                '${e.key}: ${e.value}',
                style: const pw.TextStyle(
                  fontSize: 9.5,
                  color: PdfColors.grey700,
                ),
              ),
          ],
          pw.SizedBox(height: 12),
          ...blocks,
        ],
      ),
    );
    return doc.save();
  }

  /// Exports show `> [!NOTE]` as a quote headed "Note", not as raw marks.
  static String _nameCallouts(String body) => body.replaceAllMapped(
    RegExp(
      r'^>\s*\[!(NOTE|WARNING|IMPORTANT)\]\s*$',
      multiLine: true,
      caseSensitive: false,
    ),
    (m) {
      final word = m[1]!.toLowerCase();
      return '> **${word[0].toUpperCase()}${word.substring(1)}**\n>';
    },
  );

  static String _resolveWikiLinks(String body) => body.replaceAllMapped(
    RegExp(r'\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]'),
    (m) => '**${(m.group(2) ?? m.group(1))!.trim()}**',
  );
}
