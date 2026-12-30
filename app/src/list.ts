// The folders and the notes in them.
import type { Card, Screen } from './api'
import { byId, el, stamp } from './dom'
import { FOLDER_COLOURS } from './theme'

export type Scope = { kind: 'all' | 'pinned' | 'unfiled' } | { kind: 'folder'; name: string }
const SORTS = { name: 'По названию', date: 'По дате', size: 'По размеру' }
export type Sort = keyof typeof SORTS
const SORT_KEY = 'sort'

export interface Actions {
  select: (path: string) => void
  setScope: (scope: Scope) => void
  noteMenu: (card: Card, x: number, y: number) => void
  folderMenu: (name: string, x: number, y: number) => void
  newFolder: () => void
  openSettings: () => void
}

const savedSort = localStorage.getItem(SORT_KEY)
let sort: Sort = savedSort && savedSort in SORTS ? (savedSort as Sort) : 'name'
export const sorts = () => Object.entries(SORTS).map(([key, label]) => ({ key: key as Sort, label, isOn: key === sort }))
export function setSort(next: Sort) {
  sort = next
  localStorage.setItem(SORT_KEY, next)
}

const byTitle = new Intl.Collator('ru', { numeric: true }).compare
function compare(a: Card, b: Card): number {
  if (a.isPinned !== b.isPinned) return a.isPinned ? -1 : 1
  if (sort === 'date') return b.modified - a.modified
  return sort === 'size' ? b.size - a.size : byTitle(a.title, b.title)
}

function isIn(scope: Scope, card: Card): boolean {
  if (scope.kind === 'folder') return card.folder === scope.name
  if (scope.kind === 'pinned') return card.isPinned
  return scope.kind === 'all' || !card.folder
}

const TITLES = { all: 'Все заметки', pinned: 'Закреплённые', unfiled: 'Без папки' }
const titleOf = (scope: Scope) => (scope.kind === 'folder' ? scope.name : TITLES[scope.kind])

/** The scope, or all notes when its folder is no longer there. */
export const validScope = (scope: Scope, screen: Screen): Scope =>
  scope.kind === 'folder' && !screen.folders.some((f) => f.name === scope.name) ? { kind: 'all' } : scope

function onMenu(button: HTMLElement, open: (x: number, y: number) => void) {
  button.oncontextmenu = (e) => {
    e.preventDefault()
    e.stopPropagation()
    // The menu key of the keyboard gives no place of its own.
    const place = button.getBoundingClientRect()
    open(e.clientX || place.left + 20, e.clientY || place.bottom)
  }
}

export function drawFolders(screen: Screen, scope: Scope, actions: Actions) {
  const row = (to: Scope, colour: string | null) => {
    const count = screen.notes.filter((card) => isIn(to, card)).length
    const dot = el('i', { className: 'dot' })
    if (colour) dot.style.background = colour
    const button = el('button', { onclick: () => actions.setScope(to) },
      dot, el('span', { textContent: titleOf(to), title: titleOf(to) }), el('small', {}, String(count)))
    if (titleOf(to) === titleOf(scope) && to.kind === scope.kind) button.setAttribute('aria-current', 'true')
    if (to.kind === 'folder') onMenu(button, (x, y) => actions.folderMenu(to.name, x, y))
    return button
  }
  const colourOf = (n: number | null) =>
    n === null ? null : FOLDER_COLOURS[((n % FOLDER_COLOURS.length) + FOLDER_COLOURS.length) % FOLDER_COLOURS.length]
  const add = el('button', { className: 'icon', textContent: '+', title: 'Новая папка', ariaLabel: 'Новая папка' })
  add.onclick = actions.newFolder
  const places = el('div', { className: 'scroll' },
    ...(['all', 'pinned', 'unfiled'] as const).map((kind) => row({ kind }, null)),
    el('h2', {}, 'Папки', add),
    ...screen.folders.map((f) => row({ kind: 'folder', name: f.name }, colourOf(f.colour))))
  const old = document.querySelector('#folders .scroll')
  const top = old?.scrollTop ?? 0
  byId('folders').replaceChildren(places,
    el('button', { className: 'settings', textContent: 'Настройки', onclick: actions.openSettings }))
  places.scrollTop = top
}

function cardItem(card: Card, actions: Actions): HTMLElement {
  const place = [card.isPinned ? '📌' : '', stamp(card.modified), card.folder].filter(Boolean).join(' · ')
  const button = el('button', { onclick: () => actions.select(card.path) },
    el('strong', {}, card.title), el('p', {}, card.isSecret ? '🔒 Текст скрыт' : card.text), el('small', {}, place))
  button.dataset.path = card.path
  onMenu(button, (x, y) => actions.noteMenu(card, x, y))
  return el('li', {}, button)
}

export function drawCards(screen: Screen, scope: Scope, actions: Actions) {
  const shown = screen.notes.filter((card) => isIn(scope, card)).sort(compare)
  byId('scope-title').textContent = titleOf(scope)
  byId('scope-count').textContent = String(shown.length)
  const list = byId('cards')
  const top = list.scrollTop
  const focused = (document.activeElement as HTMLElement | null)?.dataset.path
  list.replaceChildren(...shown.map((card) => cardItem(card, actions)))
  if (!shown.length) list.append(el('li', { className: 'empty' }, 'Здесь пока нет заметок'))
  list.scrollTop = top
  markCurrent(screen.tabs.current)
  if (focused) cardButton(focused)?.focus({ preventScroll: true })
}

const cardButton = (path: string) => byId('cards').querySelector<HTMLElement>(`[data-path="${CSS.escape(path)}"]`)

export function markCurrent(path: string | null, scrollTo = false) {
  byId('cards').querySelector('[aria-current]')?.removeAttribute('aria-current')
  const button = path === null ? null : cardButton(path)
  button?.setAttribute('aria-current', 'true')
  if (scrollTo) button?.scrollIntoView({ block: 'nearest' })
}

export function drawTabs(screen: Screen, select: (path: string) => void, close: (path: string) => void) {
  const host = byId('tabs')
  const titles = new Map(screen.notes.map((card) => [card.path, card.title]))
  const { open, current } = screen.tabs
  host.hidden = open.length < 2
  host.replaceChildren(...open.map((path) => {
    const title = titles.get(path) ?? path
    const tab = el('button', { role: 'tab', textContent: title, title, onclick: () => select(path) })
    tab.setAttribute('aria-selected', String(path === current))
    const cross = el('button', { className: 'icon', textContent: '×', title: 'Закрыть (Ctrl+W)', tabIndex: -1 })
    cross.ariaLabel = `Закрыть «${title}»`
    cross.onclick = () => close(path)
    const box = el('span', { className: 'tab', onauxclick: (e) => { if (e.button === 1) close(path) } }, tab, cross)
    // Else the middle button starts scrolling the page.
    box.onmousedown = (e) => { if (e.button === 1) e.preventDefault() }
    return box
  }))
  host.querySelector('[aria-selected=true]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}
