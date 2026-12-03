import 'package:blobnot/models/note.dart';
import 'package:blobnot/ui/note_list.dart';
import 'package:flutter_test/flutter_test.dart';

Note _note(String title, String body) => Note(
  path: '/v/$title.md',
  title: title,
  body: body,
  modified: DateTime(2026),
);

void main() {
  test('the list line does not repeat the note title', () {
    expect(firstLineOf(_note('Claude', 'Claude улучшения')), 'улучшения');
    expect(
      firstLineOf(_note('Deep Seek', '# Deep Seek — (DSH)\nmore')),
      '(DSH)',
    );
    // A leading underscore in the name still counts as the same title.
    expect(
      firstLineOf(_note('_Карта блокнота', '# Карта блокнота\n\nОглавление')),
      'Оглавление',
    );
    expect(firstLineOf(_note('Plan', 'Plan\nnext steps')), 'next steps');
    // Only the whole name: a longer word that starts with it stays.
    expect(firstLineOf(_note('Plan', 'Planning ahead')), 'Planning ahead');
  });
}
