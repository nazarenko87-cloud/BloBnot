// What stands under the open note: its length, tags, links to it and files.
import { drawFiles } from './attach'
import { openMenuUnder } from './dialogs'
import { byId, el, isPhone, sign } from './dom'
import { dayAndTime, stamp, tr } from './i18n'
import * as pane from './pane'
import { removeReminder, setReminder } from './reminders'
import { current, run, screen, select } from './state'

const WORDS_A_MINUTE = 200
const FEW_TAGS = 4

export const reminderOf = (title: string) =>
  screen.reminders.find((reminder) => reminder.id === null && reminder.title === title)?.when ?? null

/** Lists the notes with a tag. */
let showTag = (_tag: string) => {}
export const watchTags = (told: typeof showTag) => { showTag = told }

/** The parts that are open; they stay so from note to note. */
const unfolded = new Set<string>()
function part(name: string, title: string, ...content: Node[]) {
  const box = el('details', { open: unfolded.has(name) }, el('summary', {}, title, sign('down')), el('div', {}, ...content))
  box.ontoggle = () => { if (box.open) unfolded.add(name); else unfolded.delete(name) }
  return box
}

function linking() {
  const card = current()!
  return screen.notes.filter((other) => other !== card && other.links.includes(card.title.toLowerCase()))
}

function drawParts(host: HTMLElement) {
  const card = current()!
  const facts = `${tr('{count} words', { count: card.words })} · ${tr('Last change: {date}', { date: stamp(card.modified) })}`
  host.append(el('div', { className: 'facts' }, el('small', {}, facts),
    ...card.tags.slice(0, FEW_TAGS).map((tag) => el('button', { title: tr('Show the notes with this tag'), onclick: () => showTag(tag) }, `#${tag}`)),
    el('button', { onclick: pane.addTag }, tr('+ Add tag'))))
  const links = linking()
  if (links.length) host.append(part('links', tr('Backlinks ({count})', { count: links.length }),
    ...links.map((other) => el('button', { onclick: () => select(other.path) }, sign('back'), el('span', {}, other.title)))))
  const files = el('div', { className: 'files' })
  const count = drawFiles(files)
  if (count) host.append(part('files', tr('Attachments ({count})', { count }), files))
}

function drawLine(host: HTMLElement) {
  const card = current()!
  const when = reminderOf(card.title)
  if (when !== null) {
    const button = el('button', { onclick: () => openMenuUnder(button, [
      { label: tr('Change the reminder'), run: () => run(() => setReminder(card.title, when)) },
      { label: tr('Remove the reminder'), run: () => removeReminder(card.title) },
    ]) }, sign('bell'), dayAndTime(new Date(when)))
    host.append(button)
  }
  const links = linking()
  if (links.length) {
    const button = el('button', { onclick: () => openMenuUnder(button,
      links.map((other) => ({ label: other.title, run: () => select(other.path) }))) },
    tr('Backlinks ({count})', { count: links.length }))
    host.append(button)
  }
  const minutes = Math.max(1, Math.ceil(card.words / WORDS_A_MINUTE))
  host.append(el('small', {}, tr('{n} words · {m} min', { n: card.words, m: minutes })))
}

export function drawFoot() {
  const card = current()
  const host = byId('foot')
  host.hidden = !card || !pane.isShown() || card.path !== pane.currentPath()
  host.replaceChildren()
  if (host.hidden) return
  if (isPhone()) drawLine(host)
  else drawParts(host)
}
