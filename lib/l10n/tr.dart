import 'strings_ru.dart';
import 'strings_uk.dart';

/// Interface languages besides English, whose texts are the keys.
const Map<String, Map<String, String>> _tables = {
  'ru': stringsRu,
  'uk': stringsUk,
};

/// Language of the interface: 'en', 'ru' or 'uk'. Set by the app from the
/// settings (see [resolveLanguage]) before anything is drawn.
String appLanguage = 'en';

/// The language for a setting of 'system' | 'en' | 'ru' | 'uk', given the
/// computer's own one. A language there is no translation for is English.
String resolveLanguage(String setting, String system) {
  final wanted = setting == 'system' ? system : setting;
  return _tables.containsKey(wanted) ? wanted : 'en';
}

/// [english] in the interface language; `{name}` places are filled in from
/// [values]. A text without a translation is shown in English.
String tr(String english, [Map<String, Object?> values = const {}]) {
  var text = _tables[appLanguage]?[english] ?? english;
  for (final e in values.entries) {
    text = text.replaceAll('{${e.key}}', '${e.value}');
  }
  return text;
}
