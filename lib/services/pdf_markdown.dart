import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Turns a note's Markdown into PDF blocks that keep its formatting:
/// headings, bold / italic / struck / code text, links, lists with their
/// checkboxes, quotes, code blocks, rules and tables.
///
/// Every block is a separate widget, and a code block is one widget per
/// line, so a [pw.MultiPage] can break the note between pages anywhere.
class PdfMarkdown {
  PdfMarkdown({required this.accent});

  /// Colour of links, list markers and the quote bar.
  final PdfColor accent;

  static const _headingSizes = [20.0, 16.5, 14.0, 12.5, 11.5, 11.0];
  static const _body = 11.0;
  static const _grey = PdfColor.fromInt(0xFF6B6B6B);
  static const _rule = PdfColor.fromInt(0xFFD0D0D0);
  static const _wash = PdfColor.fromInt(0xFFF2F2F2);

  List<pw.Widget> convert(String markdown) {
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(markdown);
    return [for (final node in nodes) ..._block(node, 0)];
  }

  List<pw.Widget> _block(md.Node node, int depth) {
    if (node is md.Text) {
      return node.text.trim().isEmpty
          ? const []
          : [
              _paragraph([pw.TextSpan(text: node.text)]),
            ];
    }
    if (node is! md.Element) return const [];
    final tag = node.tag;
    final children = node.children ?? const <md.Node>[];
    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final level = int.parse(tag.substring(1));
        return [
          pw.Padding(
            padding: pw.EdgeInsets.only(top: level <= 2 ? 10 : 6, bottom: 4),
            child: pw.RichText(
              text: pw.TextSpan(
                style: pw.TextStyle(
                  fontSize: _headingSizes[level - 1],
                  fontWeight: pw.FontWeight.bold,
                ),
                children: _inline(children, const pw.TextStyle()),
              ),
            ),
          ),
        ];
      case 'p':
        return [_paragraph(_inline(children, const pw.TextStyle()))];
      case 'ul' || 'ol':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        var n = start;
        return [
          for (final item in children.whereType<md.Element>())
            _listItem(item, tag == 'ol' ? '${n++}.' : '•', depth),
        ];
      case 'blockquote':
        return [
          pw.Container(
            margin: const pw.EdgeInsets.symmetric(vertical: 4),
            padding: const pw.EdgeInsets.only(left: 10),
            decoration: pw.BoxDecoration(
              border: pw.Border(left: pw.BorderSide(color: accent, width: 2)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [for (final c in children) ..._block(c, depth)],
            ),
          ),
        ];
      case 'pre':
        final code = node.textContent.replaceAll(RegExp(r'\n$'), '');
        return [
          for (final line in code.split('\n'))
            pw.Container(
              width: double.infinity,
              color: _wash,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 1,
              ),
              child: pw.Text(
                line.isEmpty ? ' ' : line,
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            ),
          pw.SizedBox(height: 6),
        ];
      case 'hr':
        return [pw.Divider(color: _rule, thickness: 0.8, height: 16)];
      case 'table':
        return [_table(node)];
      default:
        final spans = _inline(children, const pw.TextStyle());
        return spans.isEmpty ? const [] : [_paragraph(spans)];
    }
  }

  pw.Widget _paragraph(List<pw.InlineSpan> spans) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.RichText(
      text: pw.TextSpan(
        style: const pw.TextStyle(fontSize: _body, lineSpacing: 2),
        children: spans,
      ),
    ),
  );

  pw.Widget _listItem(md.Element item, String marker, int depth) {
    final children = item.children ?? const <md.Node>[];
    // A task item starts with a checkbox; its box replaces the bullet.
    final box = children.whereType<md.Element>().where((e) => e.tag == 'input');
    final checked = box.isNotEmpty && box.first.attributes['checked'] != null;
    final rest = children.where((c) => !(c is md.Element && c.tag == 'input'));
    final inline = <md.Node>[];
    final blocks = <pw.Widget>[];
    void flushInline() {
      if (inline.isEmpty) return;
      final spans = _inline(List.of(inline), const pw.TextStyle());
      if (spans.isNotEmpty) blocks.add(_paragraph(spans));
      inline.clear();
    }

    for (final c in rest) {
      if (c is md.Element && _blockTags.contains(c.tag)) {
        flushInline();
        blocks.addAll(_block(c, depth + 1));
      } else {
        inline.add(c);
      }
    }
    flushInline();
    return pw.Padding(
      padding: pw.EdgeInsets.only(left: depth * 14.0),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 16,
            child: box.isNotEmpty
                // Aligned, not stretched to the marker column's width.
                ? pw.Align(
                    alignment: pw.Alignment.topLeft,
                    child: _checkbox(checked),
                  )
                : pw.Text(
                    marker,
                    style: pw.TextStyle(fontSize: _body, color: accent),
                  ),
          ),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: blocks,
            ),
          ),
        ],
      ),
    );
  }

  static const _blockTags = {
    'p', 'ul', 'ol', 'blockquote', 'pre', 'table', 'hr', //
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
  };

  pw.Widget _checkbox(bool checked) => pw.Container(
    width: 9,
    height: 9,
    margin: const pw.EdgeInsets.only(top: 3),
    decoration: pw.BoxDecoration(
      color: checked ? accent : null,
      border: pw.Border.all(color: checked ? accent : _grey, width: 0.8),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(1.5)),
    ),
  );

  pw.Widget _table(md.Element table) {
    final rows = <pw.TableRow>[];
    for (final section
        in (table.children ?? const []).whereType<md.Element>()) {
      final head = section.tag == 'thead';
      for (final tr in (section.children ?? const []).whereType<md.Element>()) {
        rows.add(
          pw.TableRow(
            decoration: head ? const pw.BoxDecoration(color: _wash) : null,
            children: [
              for (final cell
                  in (tr.children ?? const []).whereType<md.Element>())
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: pw.RichText(
                    // |--:| and |:-:| columns keep their alignment.
                    textAlign: switch (cell.attributes['align']) {
                      'right' => pw.TextAlign.right,
                      'center' => pw.TextAlign.center,
                      _ => pw.TextAlign.left,
                    },
                    text: pw.TextSpan(
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: head ? pw.FontWeight.bold : null,
                      ),
                      children: _inline(
                        cell.children ?? const [],
                        const pw.TextStyle(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      }
    }
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Table(
        border: const pw.TableBorder(
          top: pw.BorderSide(color: _rule, width: 0.8),
          bottom: pw.BorderSide(color: _rule, width: 0.8),
          horizontalInside: pw.BorderSide(color: _rule, width: 0.6),
        ),
        children: rows,
      ),
    );
  }

  List<pw.InlineSpan> _inline(List<md.Node> nodes, pw.TextStyle style) {
    final spans = <pw.InlineSpan>[];
    for (final node in nodes) {
      if (node is md.Text) {
        spans.add(pw.TextSpan(text: node.text, style: style));
        continue;
      }
      if (node is! md.Element) continue;
      final children = node.children ?? const <md.Node>[];
      switch (node.tag) {
        case 'strong' || 'b':
          spans.addAll(
            _inline(children, style.copyWith(fontWeight: pw.FontWeight.bold)),
          );
        case 'em' || 'i':
          spans.addAll(
            _inline(children, style.copyWith(fontStyle: pw.FontStyle.italic)),
          );
        case 'del':
          spans.addAll(
            _inline(
              children,
              style.copyWith(decoration: pw.TextDecoration.lineThrough),
            ),
          );
        case 'code':
          spans.add(
            pw.TextSpan(
              text: node.textContent,
              style: style.copyWith(
                fontSize: 9.5,
                background: const pw.BoxDecoration(color: _wash),
              ),
            ),
          );
        case 'a':
          spans.addAll(
            _inline(
              children,
              style.copyWith(
                color: accent,
                decoration: pw.TextDecoration.underline,
              ),
            ),
          );
        case 'br':
          spans.add(pw.TextSpan(text: '\n', style: style));
        case 'img':
          final alt = node.attributes['alt'] ?? '';
          if (alt.isNotEmpty) {
            spans.add(
              pw.TextSpan(
                text: '[$alt]',
                style: style.copyWith(color: _grey),
              ),
            );
          }
        case 'input':
          final checked = node.attributes['checked'] != null;
          spans.add(pw.WidgetSpan(child: _checkbox(checked)));
          spans.add(pw.TextSpan(text: ' ', style: style));
        default:
          spans.addAll(_inline(children, style));
      }
    }
    return spans;
  }
}
