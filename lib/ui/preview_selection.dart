import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Copies a selection in the preview the way it reads on screen.
///
/// Flutter's own delegate glues the selected pieces together with nothing
/// between them, so two paragraphs came out as one line and a table as
/// "Mini 2Narrower widthMini 1Compact length". Here each piece is placed by
/// where it is drawn: a piece below the previous one starts a new line, a
/// piece further along the same line (the next table cell) is joined with a
/// tab — so a copied table pastes into a spreadsheet cell by cell — and
/// pieces that touch (bold or a link inside a sentence) join directly.
class ReadingOrderSelectionDelegate extends StaticSelectionContainerDelegate {
  /// Horizontal gap, in logical pixels, that makes two pieces on one line
  /// separate cells rather than parts of one sentence.
  static const double cellGap = 8;

  @override
  SelectedContent? getSelectedContent() {
    final parts = <(Rect, String)>[];
    for (final selectable in selectables) {
      final content = selectable.getSelectedContent();
      if (content == null || content.plainText.isEmpty) continue;
      final rect = MatrixUtils.transformRect(
        selectable.getTransformTo(null),
        Offset.zero & selectable.size,
      );
      parts.add((rect, content.plainText));
    }
    if (parts.isEmpty) return null;
    final text = StringBuffer(parts.first.$2);
    for (var i = 1; i < parts.length; i++) {
      final previous = parts[i - 1].$1;
      final current = parts[i].$1;
      if (current.top >= previous.bottom - 1) {
        text.write('\n');
      } else if (current.left - previous.right > cellGap) {
        text.write('\t');
      }
      text.write(parts[i].$2);
    }
    return SelectedContent(plainText: text.toString());
  }
}

/// Notes up to this many characters are previewed whole. Longer ones (a few
/// exported logs of hundreds of thousands of characters) are built piece by
/// piece as they scroll into view, so opening them and typing beside them in
/// the split view stays quick.
const int kWholePreviewLimit = 150000;

/// Splits [markdown] into pieces of at least [size] characters, cutting only
/// at a blank line outside a code block — never inside a paragraph, list
/// item, table or fence.
List<String> splitMarkdownForPreview(String markdown, {int size = 30000}) {
  final pieces = <String>[];
  final current = StringBuffer();
  var inFence = false;
  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) inFence = !inFence;
    if (!inFence && line.trim().isEmpty && current.length >= size) {
      pieces.add(current.toString());
      current.clear();
      continue;
    }
    if (current.isNotEmpty) current.write('\n');
    current.write(line);
  }
  if (current.isNotEmpty || pieces.isEmpty) pieces.add(current.toString());
  return pieces;
}

/// One piece of a long note's preview, with its own reading-order copying.
class PreviewPiece extends StatefulWidget {
  const PreviewPiece({super.key, required this.child});

  final Widget child;

  @override
  State<PreviewPiece> createState() => _PreviewPieceState();
}

class _PreviewPieceState extends State<PreviewPiece> {
  final _delegate = ReadingOrderSelectionDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _delegate, child: widget.child);
}
