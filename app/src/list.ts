// The folders and the notes in them.
import type { Card, Screen } from './api'
import { byId, el, iconButton, sign } from './dom'
import { stamp, tr } from './i18n'
import { secretText } from './signs'
import { folderColour } from './theme'
import * as views from './views'

export type Scope = { kind: 'all' | 'pinned' | 'unfiled' } | { kind: 'folder' | 'tag'; name: string }
const SORTS = { name: 'By name', date: 'By date', size: 'By size' }
export type Sort = keyof typeof SORTS
const SORT_KEY = 'sort'
/** So many tags are listed until all are asked for. */
const FEW_TAGS = 12
let hasAllTags = false

export interface Actions {
  select: (path: string) => void
  setScope: (scope: Scope) => void
  noteMenu: (card: Card, x: number, y: number) => void
  folderMenu: (name: string, x: number, y: number) => void
  newFolder: () => void
  /** The places above the folders, and the tools below them. */
  views: { label: string; view: views.View }[]
  tools: { label: string; sign: string; run: () => void }[]
}

const savedSort = localStorage.getItem(SORT_KEY)
let sort: Sort = savedSort && savedSort in SORTS ? (savedSort as Sort) : 'name'
export const sorts = () => Object.entries(SORTS).map(([key, label]) => ({ key: key as Sort, label: tr(label), isOn: key === sort }))
export function setSort(next: Sort) {
  sort = next
  localStorage.setItem(SORT_KEY, next)
}

const byTitle = new Intl.Collator(undefined, { numeric: true }).compare
function compare(a: Card, b: Card): number {
  if (a.isPinned !== b.isPinned) return a.isPinned ? -1 : 1
  if (sort === 'date') return b.modified - a.modified
  return sort === 'size' ? b.size - a.size : byTitle(a.title, b.title)
}

function isIn(scope: Scope, card: Card): boolean {
  if (scope.kind === 'folder') return card.folder === scope.name
  if (scope.kind === 'tag') return card.tags.includes(scope.name)
  if (scope.kind === 'pinned') return card.isPinned
  return scope.kind === 'all' || !card.folder
}

const TITLES = { all: 'All notes', pinned: 'Pinned', unfiled: 'Root folder' }
const titleOf = (scope: Scope) =>
  scope.kind === 'folder' ? scope.name : scope.kind === 'tag' ? `#${scope.name}` : tr(TITLES[scope.kind])

/** The scope, or all notes when its folder or tag is no longer there. */
export function validScope(scope: Scope, screen: Screen): Scope {
  const isThere = scope.kind === 'folder' ? screen.folders.some((f) => f.name === scope.name)
    : scope.kind !== 'tag' || screen.notes.some((card) => card.tags.includes(scope.name))
  return isThere ? scope : { kind: 'all' }
}

/** Every tag, the most used first. */
function tagsOf(screen: Screen): string[] {
  const counts = new Map<string, number>()
  for (const tag of screen.notes.flatMap((card) => card.tags)) counts.set(tag, (counts.get(tag) ?? 0) + 1)
  return [...counts].sort((a, b) => b[1] - a[1] || byTitle(a[0], b[0])).map(([tag]) => tag)
}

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
    const dot = el('i', { className: 'dot', hidden: to.kind === 'tag' })
    if (colour) dot.style.background = colour
    const button = el('button', { onclick: () => { views.show(null); actions.setScope(to) } },
      dot, el('span', { textContent: titleOf(to), title: titleOf(to) }), el('small', {}, String(count)))
    const isShown = views.shownName() === null && titleOf(to) === titleOf(scope) && to.kind === scope.kind
    if (isShown) button.setAttribute('aria-current', 'true')
    if (to.kind === 'folder') onMenu(button, (x, y) => actions.folderMenu(to.name, x, y))
    return button
  }
  const viewButton = ({ label, view }: Actions['views'][number]) => {
    const count = view.name === 'tasks' && screen.hot.open.length ? [el('small', {}, String(screen.hot.open.length))] : []
    const button = el('button', { onclick: () => { views.show(view); drawFolders(screen, scope, actions) } }, el('span', {}, tr(label)), ...count)
    if (view.name === 'tasks') button.className = 'hot-place'
    if (views.shownName() === view.name) button.setAttribute('aria-current', 'true')
    return button
  }
  const tags = tagsOf(screen)
  const more = el('button', { onclick: () => { hasAllTags = !hasAllTags; drawFolders(screen, scope, actions) } },
    el('small', {}, hasAllTags ? tr('Show fewer') : tr('Show all {count}', { count: tags.length })))
  const places = el('div', { className: 'scroll' }, ...actions.views.map(viewButton), el('hr'),
    ...(['all', 'pinned', 'unfiled'] as const).map((kind) => row({ kind }, null)),
    el('h2', {}, tr('Folders'), iconButton('plus', tr('New folder'), actions.newFolder)),
    ...screen.folders.map((f) => row({ kind: 'folder', name: f.name }, folderColour(f.colour))),
    ...(tags.length ? [el('h2', {}, tr('Tags'))] : []),
    ...(hasAllTags ? tags : tags.slice(0, FEW_TAGS)).map((name) => row({ kind: 'tag', name }, null)),
    ...(tags.length > FEW_TAGS ? [more] : []))
  const old = document.querySelector('#folders .scroll')
  const top = old?.scrollTop ?? 0
  byId('folders').replaceChildren(places,
    el('div', { className: 'tools' }, ...actions.tools.map((tool) => iconButton(tool.sign, tr(tool.label), tool.run))))
  places.scrollTop = top
}

function cardItem(card: Card, reminded: Set<string>, actions: Actions): HTMLElement {
  const hasReminder = card.lineReminders.length || reminded.has(card.title)
  const signs = [...(hasReminder ? [sign('bell', tr('Reminders'))] : []), ...(card.isPinned ? [sign('pin', tr('Pinned'))] : [])]
  const place = [stamp(card.modified), card.folder].filter(Boolean).join(' · ')
  const button = el('button', { onclick: () => actions.select(card.path) },
    el('strong', {}, card.glyph ? `${card.glyph} ${card.title}` : card.title),
    el('p', {}, ...(card.isSecret ? secretText() : [card.text])), el('small', {}, ...signs, place))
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
  const reminded = new Set(screen.reminders.filter((r) => r.id === null).map((r) => r.title))
  list.replaceChildren(...shown.map((card) => cardItem(card, reminded, actions)))
  if (!shown.length) list.append(el('li', { className: 'empty' }, tr('No notes here yet.')))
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
    const cross = iconButton('close', `${tr('Close tab')} (Ctrl+W)`, () => close(path))
    cross.tabIndex = -1
    const box = el('span', { className: 'tab', onauxclick: (e) => { if (e.button === 1) close(path) } }, tab, cross)
    // Else the middle button starts scrolling the page.
    box.onmousedown = (e) => { if (e.button === 1) e.preventDefault() }
    return box
  }))
  host.querySelector('[aria-selected=true]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}
