// The menu at the left side of the phone.
import { openCalculator } from './calculator'
import { openDialog } from './dialogs'
import { el } from './dom'
import { tasksView } from './hot'
import { tr } from './i18n'
import { overview } from './overview'
import { type Filter, setFilter } from './phonehome'
import { type Storage, openSettings } from './settings'
import { openShelf } from './shelf'
import { run, screen } from './state'
import { table } from './tableview'
import { folderColour } from './theme'
import * as views from './views'

export function openDrawer(storage: Storage[]) {
  const button = (label: string, go: () => void, ...more: HTMLElement[]) =>
    el('button', { onclick: () => { dialog.close(); go() } }, ...more.slice(0, -1), el('span', {}, label), ...more.slice(-1))
  const row = (label: string, go: () => void, count = 0) => button(tr(label), go, el('small', {}, count ? String(count) : ''))
  const tasks = row('Hot tasks', () => views.show(tasksView), screen.hot.open.length)
  tasks.className = 'hot-place'
  const show = (filter: Filter) => () => setFilter(filter)
  const folders = screen.folders.map(({ name, colour }) => {
    const dot = el('i', { className: 'dot' })
    dot.style.background = folderColour(colour) ?? ''
    const count = screen.notes.filter((card) => card.folder === name).length
    return button(name, show({ folder: name }), dot, el('small', {}, String(count)))
  })
  const glyphs = [...new Set(screen.notes.flatMap((card) => card.glyph ?? []))].sort()
  const { dialog } = openDialog('drawer', tr('Open navigation menu'), el('h1', {}, 'BloBnot'),
    row('Notes', show({})),
    tasks,
    row('Dashboard', () => views.show(overview)),
    row('Table', () => views.show(table)),
    ...(folders.length ? [el('h2', {}, tr('Folders')), ...folders] : []),
    ...(glyphs.length ? [el('h2', {}, tr('Glyphs')), el('div', { className: 'glyphs' },
      ...glyphs.map((glyph) => el('button', { onclick: () => { dialog.close(); setFilter({ glyph }) } }, glyph)))] : []),
    el('hr'),
    row('Archive', () => run(() => openShelf('archive'))),
    row('Trash', () => run(() => openShelf('trash'))),
    row('Calculator', openCalculator),
    row('Settings', () => openSettings(storage)))
}
