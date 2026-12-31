// The overview: numbers, the calendar of reminders and how much was written.
import * as api from './api'
import { ask, openDialog, showError } from './dialogs'
import { el, iconButton } from './dom'
import { tasksView } from './hot'
import { clock, day, monthTitle, tr, weekdays } from './i18n'
import { localIso } from './marks'
import { change, run, screen, select } from './state'
import * as views from './views'
import type { View } from './views'

const WEEKS = 26
interface Mark { when: Date; title: string; path: string | null; id: string | null }

let month = new Date()
let host: HTMLElement

function marks(): Mark[] {
  const paths = new Map(screen.notes.map((card) => [card.title, card.path]))
  return [
    ...screen.reminders.map(({ id, title, when }) =>
      ({ id, title, when: new Date(when), path: id === null ? paths.get(title) ?? null : null })),
    ...screen.notes.flatMap((card) => card.lineReminders.map((when) =>
      ({ id: null, title: card.title, path: card.path, when: new Date(when) }))),
  ].sort((a, b) => a.when.getTime() - b.when.getTime())
}

/** The reminders of one day, and a way to add one of its own. */
async function openDay(date: Date) {
  const title = day(date)
  const list = el('ul', { className: 'rows' })
  const fill = () => {
    const found = marks().filter((mark) => mark.when.toDateString() === date.toDateString())
    list.replaceChildren(...found.map((mark) => {
      const { path, id } = mark
      return el('li', {}, el('small', {}, clock(mark.when)),
        path ? el('button', { className: 'link', onclick: () => { dialog.close(); select(path) } }, mark.title) : el('span', {}, mark.title),
        ...(id === null ? [] : [iconButton('close', tr('Delete'), () => {
          change(() => api.deleteEvent(id)).then(fill, showError)
        })]))
    }))
    if (!found.length) list.append(el('li', { className: 'empty' }, tr('No reminders on this day.')))
  }
  const add = async () => {
    const at = localIso(new Date(date.getFullYear(), date.getMonth(), date.getDate(), 9)).slice(0, 16)
    const answer = await ask(tr('New reminder'),
      [{ label: tr('Reminder text') }, { label: tr('Day and time'), type: 'datetime-local', value: at }], tr('Save'))
    if (answer?.[0].trim()) await change(() => api.addEvent(answer[0].trim(), localIso(new Date(answer[1])))).then(fill)
  }
  const close = el('button', { onclick: () => dialog.close() }, tr('Close'))
  const { dialog } = openDialog('shelf', title, el('h2', {}, title), list,
    el('footer', {}, el('button', { onclick: () => { add().catch(showError) } }, tr('Add reminder')), close))
  fill()
}

function calendar(): HTMLElement {
  const [year, index] = [month.getFullYear(), month.getMonth()]
  const byDay = Map.groupBy(marks(), (mark) => mark.when.toDateString())
  // The week starts on Monday.
  const before = (new Date(year, index, 1).getDay() + 6) % 7
  const days = new Date(year, index + 1, 0).getDate()
  const today = new Date().toDateString()
  const cells = Array.from({ length: days }, (_, i) => {
    const date = new Date(year, index, i + 1)
    const found = byDay.get(date.toDateString()) ?? []
    const cell = el('button', { onclick: () => run(() => openDay(date)), title: found.map((mark) => mark.title).join('\n') },
      el('b', {}, String(i + 1)), ...found.slice(0, 2).map((mark) => el('small', {}, mark.title)),
      ...(found.length > 2 ? [el('small', {}, `+${found.length - 2}`)] : []))
    if (date.toDateString() === today) cell.setAttribute('aria-current', 'date')
    if (i === 0) cell.style.gridColumnStart = String(before + 1)
    return cell
  })
  const turn = (step: number) => { month = new Date(year, index + step, 1); overview.draw() }
  return el('section', { className: 'calendar' },
    el('header', {}, el('h2', {}, tr('Calendar')), iconButton('left', tr('Previous month'), () => turn(-1)),
      el('strong', {}, monthTitle(month)), iconButton('right', tr('Next month'), () => turn(1))),
    el('div', { className: 'week' }, ...weekdays().map((name) => el('small', {}, name))),
    el('div', { className: 'days' }, ...cells))
}

/** How many notes were changed last on each day of half a year. */
function activity(): HTMLElement {
  const counts = new Map<string, number>()
  for (const card of screen.notes) {
    const key = new Date(card.modified).toDateString()
    counts.set(key, (counts.get(key) ?? 0) + 1)
  }
  const now = new Date()
  const start = new Date(now.getFullYear(), now.getMonth(), now.getDate() - ((now.getDay() + 6) % 7) - WEEKS * 7)
  const cells: HTMLElement[] = []
  for (let i = 0; i < (WEEKS + 1) * 7; i++) {
    const date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)
    if (date > now) break
    const count = counts.get(date.toDateString()) ?? 0
    const cell = el('i', { title: `${day(date)}: ${count}` })
    cell.dataset.level = String(count > 5 ? 3 : count > 2 ? 2 : Math.min(count, 1))
    cells.push(cell)
  }
  return el('section', { className: 'activity' },
    el('header', {}, el('h2', {}, tr('Activity')), el('small', {}, tr('last 26 weeks'))), el('div', {}, ...cells))
}

const number = (label: string, count: number, onclick?: () => void) =>
  el(onclick ? 'button' : 'div', { className: 'number', onclick: onclick ?? null }, el('b', {}, String(count)), el('span', {}, tr(label)))

export const overview: View = {
  name: 'overview',
  build(where) {
    month = new Date()
    host = el('div', { className: 'overview' })
    where.append(el('header', {}, el('h1', {}, tr('Dashboard'))), host)
  },
  draw() {
    const top = host.scrollTop
    host.replaceChildren(
      el('div', { className: 'numbers' }, number('Notes', screen.notes.length), number('Folders', screen.folders.length),
        number('Reminders', marks().length), number('Hot tasks', screen.hot.open.length, () => views.show(tasksView))),
      calendar(), activity())
    host.scrollTop = top
  },
}
