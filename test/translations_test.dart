import 'dart:io';

import 'package:blobnot/l10n/dates.dart';
import 'package:blobnot/l10n/strings_ru.dart';
import 'package:blobnot/l10n/strings_uk.dart';
import 'package:blobnot/l10n/tr.dart';
import 'package:blobnot/ui/note_list.dart';
import 'package:flutter_test/flutter_test.dart';

final _place = RegExp(r'\{\w+\}');

void main() {
  tearDown(() => appLanguage = 'en');

  test('both languages translate the same texts', () {
    expect(stringsRu.keys.toSet().difference(stringsUk.keys.toSet()), isEmpty);
    expect(stringsUk.keys.toSet().difference(stringsRu.keys.toSet()), isEmpty);
  });

  test('a translation only uses the places its original has', () {
    for (final table in [stringsRu, stringsUk]) {
      for (final e in table.entries) {
        final known = _place.allMatches(e.key).map((m) => m[0]).toSet();
        final used = _place.allMatches(e.value).map((m) => m[0]).toSet();
        expect(used.difference(known), isEmpty, reason: e.key);
      }
    }
  });

  test('every text of the interface is translated', () {
    // A plain literal given to tr(): one string, or several joined.
    final call = RegExp(r"\btr\(\s*((?:'(?:[^'\\]|\\.)*'\s*)+)");
    final piece = RegExp(r"'((?:[^'\\]|\\.)*)'");
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.contains('l10n')) continue;
      for (final m in call.allMatches(f.readAsStringSync())) {
        final text = piece
            .allMatches(m[1]!)
            .map((p) => p[1]!)
            .join()
            .replaceAll(r'\n', '\n');
        if (!stringsRu.containsKey(text)) missing.add(text);
      }
    }
    expect(missing, isEmpty);
  });

  test('an unknown language is English, "system" follows the computer', () {
    expect(resolveLanguage('system', 'uk'), 'uk');
    expect(resolveLanguage('system', 'de'), 'en');
    expect(resolveLanguage('ru', 'en'), 'ru');
    expect(resolveLanguage('en', 'ru'), 'en');
  });

  test('dates read naturally in each language', () {
    final now = DateTime(2026, 12, 22, 12);
    expect(shortDate(DateTime(2026, 5, 9)), 'May 9');
    appLanguage = 'ru';
    expect(shortDate(DateTime(2026, 5, 9)), '9 мая');
    expect(monthTitle(DateTime(2026, 5)), 'Май 2026');
    expect(noteStampLabel(DateTime(2026, 12, 21, 9), now), 'Вчера');
    expect(noteStampLabel(DateTime(2025, 3, 1), now), '1 мар 2025');
    appLanguage = 'uk';
    expect(monthTitle(DateTime(2026, 12)), 'Грудень 2026');
    expect(weekdayNames.last, 'Нд');
  });
}
