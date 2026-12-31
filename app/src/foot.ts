// The line under the open note: its files, reminder, links to it and length.
import { drawFiles } from './attach'
import { openMenuUnder } from './dialogs'
import { byId, el, isPhone, sign } from './dom'
import { dayAndTime, tr } from './i18n'
import * as pane from './pane'
import { removeReminder, setReminder } from './reminders'
import { current, run, screen, select } from './state'

const WORDS_A_MINUTE = 200

export const reminderOf = (title: string) =>
  screen.reminders.find((reminder) => reminder.id === null && reminder.title === title)?.when ?? null

export function drawFoot() {
  const card = current()
  const host = byId('foot')
  host.hidden = !card || !pane.isShown() || card.path !== pane.currentPath()
  host.replaceChildren()
  if (!card || host.hidden) return
  if (!isPhone()) drawFiles(host)
  const when = reminderOf(card.title)
  if (when !== null) {
    const button = el('button', { onclick: () => openMenuUnder(button, [
      { label: tr('Change the reminder'), run: () => run(() => setReminder(card.title, when)) },
      { label: tr('Remove the reminder'), run: () => removeReminder(card.title) },
    ]) }, sign('bell'), dayAndTime(new Date(when)))
    host.append(button)
  }
  const title = card.title.toLowerCase()
  const linking = screen.notes.filter((other) => other !== card && other.links.includes(title))
  if (linking.length) {
    const button = el('button', { onclick: () => openMenuUnder(button,
      linking.map((other) => ({ label: other.title, run: () => select(other.path) }))) },
    tr('Backlinks ({count})', { count: linking.length }))
    host.append(button)
  }
  const minutes = Math.max(1, Math.ceil(card.words / WORDS_A_MINUTE))
  host.append(el('small', {}, tr('{n} words · {m} min', { n: card.words, m: minutes })))
}
