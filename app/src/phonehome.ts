// The first page of the phone: the notes as cards, the search and the folders.
import * as api from './api'
import { openSheet, showError } from './dialogs'
import { byId, el, sign } from './dom'
import { tasksView } from './hot'
import { mood, stamp, tr } from './i18n'
import { secretText } from './signs'
import { noteItems } from './notemenu'
import { screen, select } from './state'
import { folderColour } from './theme'
import * as views from './views'

const KEY = 'phone_home'
const FEW_TASKS = 2
interface Looks { isList: boolean; byFolder: boolean; open: string[] }
let looks: Looks = { isList: false, byFolder: false, open: [], ...JSON.parse(localStorage.getItem(KEY) ?? '{}') }

/** Goes on with the looks of 2.x until they are changed here. */
export async function takeOldLooks() {
  if (localStorage.getItem(KEY) !== null) return
  const old = await api.looksOf2x()
  if (!old) return
  const open = Array.isArray(old.open) ? old.open.filter((name) => typeof name === 'string') : []
  looks = { ...looks, byFolder: old.byFolder === true, open }
}

/** Only the notes of a folder, or with a glyph. */
export interface Filter { folder?: string; glyph?: string }
let filter: Filter = {}
/** Paths of the notes that were found; null when nothing is looked for. */
let found: Set<string> | null = null
let asked = 0

const query = () => byId<HTMLInputElement>('query')

function setLooks(next: Partial<Looks>) {
  looks = { ...looks, ...next }
  localStorage.setItem(KEY, JSON.stringify(looks))
  draw()
}

export function setFilter(next: Filter) {
  filter = next
  draw()
  byId('notes').scrollTop = 0
}

/** The folder a new note goes to. */
export const folder = () => filter.folder ?? ''

/** Takes back the search or the filter; gives whether there was one. */
export function clear(): boolean {
  if (query().value) {
    query().value = ''
    look()
    return true
  }
  const isFiltered = filter.folder !== undefined || filter.glyph !== undefined
  if (isFiltered) setFilter({})
  return isFiltered
}

/** Looks the words up again, as the notes may be others now. */
export function look() {
  const mine = ++asked
  const words = query().value.trim()
  byId('clear-query').hidden = !query().value
  if (!words) {
    found = null
    return draw()
  }
  api.matching(words).then((paths) => {
    // An answer to an earlier word may come after the newer one.
    if (mine !== asked) return
    found = new Set(paths)
    draw()
  }, showError)
}

const hasReminder = (card: api.Card) => card.lineReminders.length > 0
  || screen.reminders.some((reminder) => reminder.id === null && reminder.title === card.title)

/** The buttons as they were made last. Most notes stay as they are, and making
 *  them all anew takes a phone seconds in a large vault. */
let made = new Map<string, { key: string; button: HTMLElement }>()
/** What the page was drawn from. */
let drawn = ''

function cardButton(card: api.Card): HTMLElement {
  const colour = folderColour(screen.folders.find((f) => f.name === card.folder)?.colour ?? null)
  const key = JSON.stringify([card, colour, hasReminder(card), mood()])
  const known = made.get(card.path)
  if (known?.key === key) return known.button
  const button = makeCard(card, colour)
  made.set(card.path, { key, button })
  return button
}

function makeCard(card: api.Card, colour: string | null): HTMLElement {
  const dot = el('i', { className: 'dot' })
  if (colour) dot.style.background = colour
  const signs = [...(card.checklist ? [sign('checklist'), `${card.checklist.join('/')} `] : []),
    ...(hasReminder(card) ? [sign('bell', tr('Reminders'))] : [])]
  const button = el('button', { className: 'note' },
    el('strong', {}, card.glyph ? `${card.glyph} ${card.title}` : card.title),
    ...(signs.length ? [el('small', {}, ...signs)] : []),
    el('p', {}, ...(card.isSecret ? secretText() : [card.text])),
    el('footer', {}, ...(card.folder ? [dot, el('span', {}, card.folder)] : []), el('time', {}, stamp(card.modified))))
  button.dataset.path = card.path
  return button
}

/** Cards below each other, or in two columns filled in turn. */
function cards(notes: api.Card[]): HTMLElement {
  const buttons = notes.map(cardButton)
  if (looks.isList || notes.length < 2) return el('div', { className: 'cards' }, ...buttons)
  return el('div', { className: 'cards two' },
    ...[0, 1].map((side) => el('div', {}, ...buttons.filter((_, i) => i % 2 === side))))
}

function folderGroup(name: string, notes: api.Card[], colour: string | null): HTMLElement[] {
  const isOpen = found !== null || filter.glyph !== undefined || looks.open.includes(name)
  const dot = el('i', { className: 'dot' })
  if (colour) dot.style.background = colour
  const head = el('button', { className: 'group', ariaExpanded: String(isOpen), onclick: () =>
    setLooks({ open: looks.open.includes(name) ? looks.open.filter((other) => other !== name) : [...looks.open, name] }) },
  dot, el('span', {}, name || tr('Root folder')), el('small', {}, String(notes.length)), el('i', { className: 'i-down' }))
  return isOpen && notes.length ? [head, cards(notes)] : [head]
}

function byFolders(notes: api.Card[]): HTMLElement[] {
  const isPicky = found !== null || filter.glyph !== undefined
  return [{ name: '', colour: null }, ...screen.folders].flatMap(({ name, colour }) => {
    const mine = notes.filter((card) => card.folder === name)
    return isPicky && !mine.length ? [] : folderGroup(name, mine, folderColour(colour))
  })
}

function byPins(notes: api.Card[]): HTMLElement[] {
  const [pinned, others] = [notes.filter((card) => card.isPinned), notes.filter((card) => !card.isPinned)]
  if (!pinned.length) return [cards(others)]
  return [el('h2', {}, tr('PINNED')), cards(pinned), ...(others.length ? [el('h2', {}, tr('OTHERS')), cards(others)] : [])]
}

function hotStrip(): HTMLElement[] {
  const { open } = screen.hot
  if (!open.length || found || query().value.trim()) return []
  return [el('button', { className: 'hot', onclick: () => views.show(tasksView) },
    el('strong', {}, tr('Hot tasks · {count}', { count: open.length })),
    ...open.slice(0, FEW_TASKS).map((task) => el('span', {}, task.text)))]
}

function drawBar() {
  const label = filter.folder ?? (filter.glyph && tr('Glyph {glyph}', { glyph: filter.glyph }))
  byId('filter').hidden = !label
  byId('filter').replaceChildren(`${label} `, sign('close'))
  const name = (button: HTMLElement, text: string) => { button.title = button.ariaLabel = tr(text) }
  query().placeholder = query().ariaLabel = tr('Search notes')
  byId('by-folder').hidden = filter.folder !== undefined
  byId('by-folder').ariaPressed = String(looks.byFolder)
  name(byId('by-folder'), looks.byFolder ? 'All notes' : 'Folders')
  byId('as-list').className = `icon ${looks.isList ? 'i-grid' : 'i-rows'}`
  name(byId('as-list'), looks.isList ? 'Grid view' : 'List view')
}

export function draw() {
  if (byId('home').hidden || !screen) return
  if (filter.folder && !screen.folders.some((f) => f.name === filter.folder)) filter = {}
  drawBar()
  const notes = screen.notes.filter((card) => (!found || found.has(card.path))
    && (filter.folder === undefined || card.folder === filter.folder)
    && (filter.glyph === undefined || card.glyph === filter.glyph)).sort((a, b) => b.modified - a.modified)
  const isGrouped = looks.byFolder && filter.folder === undefined
  const empty = found ? tr('Nothing matches "{query}".', { query: query().value.trim() }) : tr('No notes yet — tap + to write one.')
  const next = JSON.stringify([notes, screen.folders, screen.reminders, screen.hot.open, looks, filter, found !== null, query().value.trim(), mood()])
  if (next === drawn) return
  drawn = next
  const paths = new Set(screen.notes.map((card) => card.path))
  made = new Map([...made].filter(([path]) => paths.has(path)))
  const host = byId('notes')
  const top = host.scrollTop
  host.replaceChildren(...hotStrip(), ...(notes.length || (isGrouped && !found) ? isGrouped ? byFolders(notes) : byPins(notes)
    : [el('p', { className: 'empty' }, empty)]))
  host.scrollTop = top
}

/** The cards are kept from drawing to drawing, so they have no handlers of their
 *  own: one would hold on to all the notes it was drawn with. */
function listenToCards() {
  const pathOf = (e: Event) => (e.target as Element).closest<HTMLElement>('.note')?.dataset.path
  byId('notes').onclick = (e) => {
    const path = pathOf(e)
    if (path !== undefined) select(path)
  }
  // A long press asks for it.
  byId('notes').oncontextmenu = (e) => {
    const card = screen.notes.find(({ path }) => path === pathOf(e))
    if (!card) return
    e.preventDefault()
    void openSheet(noteItems(card, 0, 0), card.title)
  }
}

export function setUp() {
  listenToCards()
  query().oninput = look
  query().onkeydown = (e) => { if (e.key === 'Enter') query().blur() }
  byId('clear-query').onclick = clear
  byId('filter').onclick = () => setFilter({})
  byId('by-folder').onclick = () => setLooks({ byFolder: !looks.byFolder })
  byId('as-list').onclick = () => setLooks({ isList: !looks.isList })
}
