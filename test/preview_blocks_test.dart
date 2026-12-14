import 'package:blobnot/ui/preview_blocks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const note =
      'Intro\n\n> [!NOTE]\n> First line\n> [[Link]]\n\n'
      '```dart\n> [!WARNING] stays code\n```\n\n> plain quote\n\n'
      '> [!warning]\n> Careful';

  test('code blocks and callouts are cut out of the text', () {
    final parts = splitPreviewBlocks(note);
    expect(parts.map((p) => p.kind), [
      BlockKind.text,
      BlockKind.note,
      BlockKind.text,
      BlockKind.code,
      BlockKind.text,
      BlockKind.warning,
    ]);
    expect(parts[1].text, 'First line\n[[Link]]');
    expect(parts[4].text, contains('> plain quote'));
    expect(codeOf(parts[3].text), '> [!WARNING] stays code');
  });
}
