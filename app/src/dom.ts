export const byId = <T extends HTMLElement>(id: string) => document.getElementById(id) as T

/** An element with its properties and children. Texts are never read as HTML. */
export function el<K extends keyof HTMLElementTagNameMap>(
  tag: K, props: Partial<HTMLElementTagNameMap[K]> = {}, ...children: (Node | string)[]
): HTMLElementTagNameMap[K] {
  const element = Object.assign(document.createElement(tag), props)
  element.append(...children)
  return element
}

const clock = new Intl.DateTimeFormat('ru', { hour: '2-digit', minute: '2-digit' })
const day = new Intl.DateTimeFormat('ru', { day: 'numeric', month: 'short' })
const dayOfYear = new Intl.DateTimeFormat('ru', { day: 'numeric', month: 'short', year: 'numeric' })

/** When a note was changed: the time today, else the day. */
export function stamp(millis: number, now = new Date()): string {
  const when = new Date(millis)
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1)
  if (when.toDateString() === now.toDateString()) return clock.format(when)
  if (when.toDateString() === yesterday.toDateString()) return 'Вчера'
  return (when.getFullYear() === now.getFullYear() ? day : dayOfYear).format(when)
}

const plurals = new Intl.PluralRules('ru')
export function countNotes(count: number): string {
  const word = { one: 'заметка', few: 'заметки' }[plurals.select(count) as 'one' | 'few'] ?? 'заметок'
  return `${count} ${word}`
}
