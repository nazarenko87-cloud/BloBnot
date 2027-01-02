// The texts of the window in the language of the settings. English texts are
// the keys of the tables, as in 2.x.
import ru from './strings/ru.json'
import uk from './strings/uk.json'

const TABLES: Record<string, Record<string, string>> = { ru, uk }
type Values = Record<string, string | number>

let language = ''
let dates = datesOf('en')

function datesOf(lang: string) {
  const format = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat(lang, options)
  return {
    clock: format({ hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }),
    day: format({ day: 'numeric', month: 'short' }),
    dayOfYear: format({ day: 'numeric', month: 'short', year: 'numeric' }),
    month: format({ month: 'long' }),
    weekday: format({ weekday: 'short' }),
  }
}

/** The English text in the language of the window, with its `{places}` filled in. */
export function tr(english: string, values: Values = {}): string {
  const text = TABLES[language]?.[english] ?? english
  return text.replace(/\{(\w+)\}/g, (place, name: string) => String(values[name] ?? place))
}

/** Takes the language of the settings; gives whether it is another one now. */
export function setLanguage(setting: string): boolean {
  const wanted = setting === 'system' ? navigator.language.slice(0, 2) : setting
  const next = wanted in TABLES ? wanted : 'en'
  if (next === language) return false
  language = next
  dates = datesOf(next)
  document.documentElement.lang = next
  for (const element of document.querySelectorAll<HTMLElement>('[data-tr]')) element.textContent = tr(element.dataset.tr!)
  for (const element of document.querySelectorAll<HTMLElement>('[data-tip]')) {
    element.title = element.ariaLabel = tr(element.dataset.tip!)
  }
  return true
}

/** Why something failed: a problem the program knows, or the system's words. */
export function errorText(error: unknown): string {
  const known = error as { text?: string; values?: Values } | null
  return typeof known?.text === 'string' ? tr(known.text, known.values) : String(error)
}

/** `count` notes; Russian and Ukrainian texts do without a plural. */
export const countNotes = (count: number) => tr(count === 1 ? '{count} note' : '{count} notes', { count })

export const clock = (when: Date) => dates.clock.format(when)
/** "Dec 9" this year, "Dec 9, 2025" before; Russian and Ukrainian go without the word for a year. */
export const day = (when: Date) =>
  (when.getFullYear() === new Date().getFullYear() ? dates.day : dates.dayOfYear).format(when).replace(/\s[гр]\.$/, '')
export const dayAndTime = (when: Date) => `${day(when)}, ${clock(when)}`

/** When a note was changed: the time today, else the day. */
export function stamp(millis: number, now = new Date()): string {
  const when = new Date(millis)
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1)
  if (when.toDateString() === now.toDateString()) return clock(when)
  return when.toDateString() === yesterday.toDateString() ? tr('Yesterday') : day(when)
}

/** What dates and words look like now: a day later "15:40" is "Yesterday". */
export const mood = () => `${language} ${new Date().toDateString()}`

/** "December 2026". */
export function monthTitle(when: Date): string {
  const name = dates.month.format(when)
  return `${name[0].toUpperCase()}${name.slice(1)} ${when.getFullYear()}`
}

/** Short names of the days, Monday first; the 1st of January 2024 was one. */
export const weekdays = () => [1, 2, 3, 4, 5, 6, 7].map((date) => dates.weekday.format(new Date(2024, 0, date)))
