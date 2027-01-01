// The list of the notes: those opened last, the pinned ones, and the folders.
import * as api from './api'
import { showError } from './dialogs'
import { byId, el, iconButton, sign } from './dom'
import { stamp, tr } from './i18n'
import { secretText } from './signs'
import { screen } from './state'
import { folderColour } from './theme'

const SORTS = { name: 'By name', date: 'By date', size: 'By size' }
export type Sort = keyof typeof SORTS
const SORT_KEY = 'sort'
const OPEN_KEY = 'open_folders'
const FEW_RECENT = 6
const FEW_TAGS = 2

export interface Actions {
  select: (path: string) => void
  noteMenu: (card: api.Card, x: number, y: number) => void
  folderMenu: (name: string, x: number, y: number) => void
}

const savedSort = localStorage.getItem(SORT_KEY)
let sort: Sort = savedSort && savedSort in SORTS ? (savedSort as Sort) : 'name'
export const sorts = () => Object.entries(SORTS).map(([key, label]) => ({ key: key as Sort, label: tr(label), isOn: key === sort }))
export function setSort(next: Sort) {
  sort = next
  localStorage.setItem(SORT_KEY, next)
}

const byTitle = new Intl.Collator(undefined, { numeric: true }).compare
function compare(a: api.Card, b: api.Card): number {
  if (sort === 'date') return b.modified - a.modified
  return sort === 'size' ? b.size - a.size : byTitle(a.title, b.title)
}

const unfolded = new Set<string>(JSON.parse(localStorage.getItem(OPEN_KEY) ?? '[]'))
let isRecentOpen = false
const keepUnfolded = () => localStorage.setItem(OPEN_KEY, JSON.stringify([...unfolded]))
export function unfold(folder: string) {
  unfolded.add(folder)
  keepUnfolded()
}
/** A folder with a new name stays as it was. */
export function renamed(from: string, to: string) {
  if (unfolded.delete(from)) unfold(to)
}

const query = () => byId<HTMLInputElement>('query')
/** Paths of the notes with the words looked for; null when nothing is. */
let found: Set<string> | null = null
let asked = 0

/** Looks the words up, or a `#tag`; then `draw` is called. */
export function look(draw: () => void) {
  const mine = ++asked
  const words = query().value.trim().toLowerCase()
  byId('clear-query').hidden = !query().value
  const show = (paths: string[] | null) => {
    // An answer to an earlier word may come after the newer one.
    if (mine !== asked) return
    found = paths && new Set(paths)
    draw()
  }
  if (!words) show(null)
  else if (words.startsWith('#')) show(screen.notes.filter((card) => card.tags.some((tag) => `#${tag}`.startsWith(words))).map((card) => card.path))
  else api.matching(words).then(show, showError)
}

/** Lists the notes with these words; all of them with none. */
export function lookFor(words: string) {
  if (query().value === words) return
  query().value = words
  query().dispatchEvent(new Event('input'))
}

function onMenu(host: HTMLElement, open: (x: number, y: number) => void) {
  host.oncontextmenu = (e) => {
    e.preventDefault()
    e.stopPropagation()
    // The menu key of the keyboard gives no place of its own.
    const place = host.getBoundingClientRect()
    open(e.clientX || place.left + 20, e.clientY || place.bottom)
  }
}

const dots = (title: string, open: (x: number, y: number) => void) =>
  iconButton('dots', title, (e) => {
    const place = (e.currentTarget as HTMLElement).getBoundingClientRect()
    open(place.left, place.bottom + 4)
  })

function noteRow(card: api.Card, reminded: Set<string>, actions: Actions): HTMLElement {
  const signs = [...(card.isPinned ? [sign('pin', tr('Pinned'))] : []),
    ...(card.lineReminders.length || reminded.has(card.title) ? [sign('ringing', tr('Reminders'))] : [])]
  const button = el('button', { onclick: () => actions.select(card.path) },
    el('span', {}, ...(card.glyph ? [`${card.glyph} `] : []), el('strong', { title: card.title }, card.title), ...signs,
      el('time', {}, stamp(card.modified))))
  const second = card.isSecret ? secretText() : card.checklist ? [card.checklist.join('/')] : []
  const tags = card.isSecret ? [] : card.tags.slice(0, FEW_TAGS)
  if (second.length || tags.length) {
    button.append(el('small', {}, el('span', {}, ...second), ...tags.map((tag) => el('em', {}, `#${tag}`))))
  }
  button.dataset.path = card.path
  const open = (x: number, y: number) => actions.noteMenu(card, x, y)
  onMenu(button, open)
  const more = dots(tr('Note actions'), open)
  // The menu key opens the same menu, and Tab goes from note to note.
  more.tabIndex = -1
  return el('li', {}, button, more)
}

function folderRow(name: string, colour: number | null, notes: api.Card[], draw: () => void, actions: Actions) {
  const isOpen = found !== null || unfolded.has(name)
  const icon = sign('folder')
  icon.style.color = folderColour(colour) ?? ''
  const button = el('button', { className: 'group', title: name, onclick: () => {
    if (!unfolded.delete(name)) unfolded.add(name)
    keepUnfolded()
    draw()
  } }, icon, el('span', {}, name), el('small', {}, String(notes.length)))
  button.ariaExpanded = String(isOpen)
  button.dataset.folder = name
  const open = (x: number, y: number) => actions.folderMenu(name, x, y)
  onMenu(button, open)
  return { head: el('div', { className: 'folder' }, button, dots(tr('Folder menu'), open)), isOpen }
}

/** The notes opened last that are not among the tabs. */
function recentRow(draw: () => void, actions: Actions): HTMLElement[] {
  const cards = new Map(screen.notes.map((card) => [card.path, card]))
  const notes = screen.tabs.recent.filter((path) => cards.has(path) && !screen.tabs.open.includes(path)).map((path) => cards.get(path)!)
  if (!notes.length || found) return []
  const head = el('button', { id: 'recent', className: 'part', onclick: () => { isRecentOpen = !isRecentOpen; draw() } },
    `${tr('RECENT')} `, el('small', {}, String(notes.length)), sign(isRecentOpen ? 'up' : 'down'))
  head.ariaExpanded = String(isRecentOpen)
  const chips = notes.slice(0, FEW_RECENT).map((card) =>
    el('button', { title: card.title, onclick: () => actions.select(card.path) }, card.title))
  return [head, ...(isRecentOpen ? [el('div', { className: 'recent' }, ...chips)] : [])]
}

export function drawNotes(actions: Actions) {
  const draw = () => drawNotes(actions)
  const list = byId('cards')
  const top = list.scrollTop
  const active = document.activeElement as HTMLElement | null
  const focused = list.contains(active) ? active!.dataset : null
  const reminded = new Set(screen.reminders.filter((r) => r.id === null).map((r) => r.title))
  const shown = screen.notes.filter((card) => !found || found.has(card.path)).sort(compare)
  const rows = (cards: api.Card[]) => el('ul', {}, ...cards.map((card) => noteRow(card, reminded, actions)))
  const pinned = shown.filter((card) => card.isPinned)
  const rest = shown.filter((card) => !card.isPinned)
  const folders = screen.folders.flatMap(({ name, colour }) => {
    const notes = rest.filter((card) => card.folder === name)
    if (found && !notes.length) return []
    const { head, isOpen } = folderRow(name, colour, notes, draw, actions)
    if (!isOpen || !notes.length) return [head]
    const sheet = el('div', { className: 'unfolded' }, head, rows(notes))
    sheet.style.setProperty('--folder', folderColour(colour) ?? 'color-mix(in srgb, var(--accent) 60%, var(--surface))')
    return [sheet]
  })
  byId('count').textContent = String(shown.length)
  byId('recents').replaceChildren(...recentRow(draw, actions))
  list.replaceChildren(...(pinned.length ? [el('h2', { className: 'part' }, tr('Pinned')), rows(pinned), el('hr')] : []),
    rows(rest.filter((card) => !card.folder)), ...folders,
    ...(shown.length || (!found && folders.length) ? [] : [el('p', { className: 'empty' }, tr(found ? 'Nothing found' : 'No notes here yet.'))]))
  list.scrollTop = top
  markCurrent(screen.tabs.current)
  if (focused?.path) cardButton(focused.path)?.focus({ preventScroll: true })
  if (focused?.folder) list.querySelector<HTMLElement>(`[data-folder="${CSS.escape(focused.folder)}"]`)?.focus({ preventScroll: true })
}

const cardButton = (path: string) => byId('cards').querySelector<HTMLElement>(`[data-path="${CSS.escape(path)}"]`)

export function markCurrent(path: string | null, scrollTo = false) {
  byId('cards').querySelector('[aria-current]')?.removeAttribute('aria-current')
  const button = path === null ? null : cardButton(path)
  button?.setAttribute('aria-current', 'true')
  if (scrollTo) button?.scrollIntoView({ block: 'nearest' })
}
