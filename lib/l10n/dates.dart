import 'tr.dart';

const _shortMonths = {
  'en': [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ],
  'ru': [
    'янв', 'фев', 'мар', 'апр', 'мая', 'июн', //
    'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
  ],
  'uk': [
    'січ', 'лют', 'бер', 'квіт', 'трав', 'черв', //
    'лип', 'серп', 'вер', 'жовт', 'лист', 'груд',
  ],
};

const _months = {
  'en': [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ],
  'ru': [
    'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', //
    'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
  ],
  'uk': [
    'Січень', 'Лютий', 'Березень', 'Квітень', 'Травень', 'Червень', //
    'Липень', 'Серпень', 'Вересень', 'Жовтень', 'Листопад', 'Грудень',
  ],
};

const _weekdays = {
  'en': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  'ru': ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'],
  'uk': ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'],
};

/// Short names of the days in the interface language, Monday first.
List<String> get weekdayNames => _weekdays[appLanguage]!;

/// "December 2026".
String monthTitle(DateTime d) =>
    '${_months[appLanguage]![d.month - 1]} ${d.year}';

/// "Dec 9", "9 дек".
String shortDate(DateTime d) {
  final month = _shortMonths[appLanguage]![d.month - 1];
  return appLanguage == 'en' ? '$month ${d.day}' : '${d.day} $month';
}

/// "09:05".
String clockTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
