// Boards of cards for plans: which one is open, its saving, and its menus.
import * as api from './api'
import * as model from './board'
import { TONES } from './boardcards'
import type { Point } from './boardlines'
import { pictureOf } from './boardpicture'
import * as sheet from './boardsheet'
import { type Item, ask, openColours, openMenu, openMenuUnder, showError, toast } from './dialogs'
import { el, iconButton } from './dom'
import { finish } from './exports'
import { errorText, tr } from './i18n'
import * as pane from './pane'
import { chooseNote } from './search'
import { change, openNote, run, screen } from './state'
import type { View } from './views'

const LAST_KEY = 'board'
const RETRY_MS = 5000

interface Open {
  name: string
  /** Its file as last read or written here. */
  base: string
  /** The same board as this program writes it. */
  saved: string
  history: model.History
}

let names: string[] = []
let open: Open | null = null
let timer = 0
/** Since when a change waits to be saved; 0 when none does. */
let changedAt = 0
let isShown = false

const parts = {
  names: el('select'), zoom: el('button'), status: el('small', { role: 'status' }), undo: el('button'), redo: el('button'),
  tools: el('div', { className: 'board-tools' }), empty: el('div', { className: 'no-board' }),
}

const textNow = () => (open ? model.serialize(sheet.withTyped(open.history.now)) : '')
/** Whether nothing would be lost if the program closed now. */
export const isSafe = () => !open || textNow() === open.saved

function saveIn(delay: number) {
  clearTimeout(timer)
  timer = window.setTimeout(() => { void pane.enqueue(save) }, delay)
}

function saveSoon() {
  changedAt ||= Date.now()
  saveIn(pane.delayFrom(changedAt))
}

/** Writes the open board when it changed. Run it in the queue. */
export async function save() {
  clearTimeout(timer)
  changedAt = 0
  if (!open) return
  if (isSafe()) {
    // Changed there and back again.
    if (parts.status.textContent === '…') parts.status.textContent = tr('Saved')
    return
  }
  const text = textNow()
  try {
    const copy = await api.saveBoard(open.name, open.base, text)
    open = { ...open, base: text, saved: text }
    parts.status.textContent = tr('Saved')
    if (copy) toast(tr('"{title}" was also changed elsewhere — that version is kept as "{copy}"', { title: open.name, copy }))
  } catch (error) {
    parts.status.textContent = tr('Not saved, trying again. {error}', { error: errorText(error) })
    if (!isShown) showError(error)
    saveIn(RETRY_MS)
  }
}

function load(name: string, text: string) {
  try {
    const now = model.parse(text)
    open = { name, base: text, saved: model.serialize(now), history: model.begin(now) }
    localStorage.setItem(LAST_KEY, name)
  } catch {
    open = null
    toast(tr('"{name}" cannot be shown as a board, its file was left as it is', { name }))
  }
}

/** Opens the board called `wanted`, or the last one; one not saved yet stays. */
async function openBoard(wanted: string | null = null) {
  await save()
  names = await api.listBoards()
  if (isSafe()) {
    const name = [wanted, open?.name, localStorage.getItem(LAST_KEY), names[0]].find((n) => n && names.includes(n))
    const text = name ? await api.readBoard(name) : ''
    // Back on the board that was left: its place in the window and its undo stay.
    if (open && name === open.name && text === open.base) return show()
    open = null
    if (name) load(name, text)
  } else if (wanted && wanted !== open!.name) toast(tr('The board is not saved yet, it stays open'))
  show(true)
}

/** Shows what became of the files meanwhile, unless something is being done here. */
async function refresh() {
  if (!isShown || sheet.isBusy()) return
  names = await api.listBoards()
  if (!open || (isSafe() && !names.includes(open.name))) return names.length || open ? openBoard() : show()
  const text = await api.readBoard(open.name).catch(() => null)
  const isOther = text !== null && text !== open.base && isSafe() && !sheet.isBusy()
  if (isOther) load(open.name, text)
  show()
}

function show(isOther = false) {
  if (!isShown) return
  parts.names.replaceChildren(...names.map((name) => el('option', { value: name, selected: name === open?.name }, name)))
  parts.names.hidden = !names.length
  parts.tools.hidden = sheet.surface.hidden = !open
  parts.empty.hidden = names.length > 0
  parts.undo.disabled = !open?.history.past.length
  parts.redo.disabled = !open?.history.future.length
  sheet.show(open?.history.now ?? model.EMPTY, isOther)
}

function setHistory(history: model.History) {
  if (!open) return
  open = { ...open, history }
  parts.status.textContent = '…'
  saveSoon()
  show()
}
const put = (next: model.Board) => { if (open && next !== open.history.now) setHistory(model.did(open.history, next)) }
const now = () => open!.history.now
const step = (walk: typeof model.undo) => { sheet.finish(); if (open) setHistory(walk(open.history)) }

function addText(at: Point) {
  const [next, id] = model.addItem(now(), at, { type: 'text', text: '' })
  put(next)
  sheet.choose([id])
  sheet.edit(id)
}

async function addNote(at: Point) {
  const note = await chooseNote()
  if (!note || !open) return
  const [next, id] = model.addItem(now(), at, { type: 'file', file: note.path })
  put(next)
  sheet.choose([id])
}

async function relink(id: string) {
  const note = await chooseNote()
  if (note && open) put(model.changeItem(now(), id, { file: note.path }))
}

/** Makes a note of a text card, which becomes the card of that note. */
async function makeNote(item: model.Item) {
  const { title, body } = model.noteFrom(item.text ?? '')
  const before = new Set(screen.notes.map((note) => note.path))
  await change(() => api.createNote(title || tr('New note'), '', body))
  const file = screen.tabs.current
  if (!file || before.has(file) || !open || !model.itemOf(now(), item.id)) return
  const { text: _, ...rest } = item
  put({ ...now(), nodes: now().nodes.map((other) => (other?.id === item.id ? { ...rest, type: 'file', file } : other)) })
}

async function nameArrow(id: string) {
  const arrow = now().edges.find((edge) => edge.id === id)
  const answer = await ask(tr('Label of the arrow'), [{ label: tr('Text'), value: arrow?.label ?? '' }], tr('Save'))
  if (answer && open) put(model.name(now(), id, answer[0].trim()))
}

function menu(at: Point, x: number, y: number) {
  const ids = sheet.chosen
  if (!ids.size) {
    return openMenu(x, y, [{ label: tr('Text here'), run: () => addText(at) }, { label: tr('Note here…'), run: () => run(() => addNote(at)) }])
  }
  const [id] = ids
  const item = ids.size === 1 ? model.itemOf(now(), id) : undefined
  const isThere = screen.notes.some((note) => note.path === item?.file)
  const own: Item[] = []
  if (item?.type === 'text') {
    own.push({ label: tr('Edit text'), run: () => sheet.edit(id) }, { label: tr('Turn into a note'), run: () => run(() => makeNote(item)) })
  } else if (item && model.isNote(item)) {
    if (isThere) own.push({ label: tr('Open note'), run: () => run(() => openNote(item.file!)) })
    own.push({ label: tr('Choose another note…'), run: () => run(() => relink(id)) })
  } else if (ids.size === 1 && !item) own.push({ label: tr('Label of the arrow…'), run: () => run(() => nameArrow(id)) })
  openMenu(x, y, [...own,
    { label: tr('Colour…'), run: () => openColours(x, y, TONES, (i) => put(model.colour(now(), ids, i === null ? null : String(i + 1)))) },
    { label: tr('Take off the board'), run: () => put(model.remove(now(), ids)) }])
}

async function createBoard() {
  const answer = await ask(tr('New board'), [{ label: tr('Name'), value: tr('Plans') }], tr('Create'))
  if (answer) await pane.enqueue(async () => openBoard(await api.createBoard(answer[0])))
}

async function renameBoard() {
  const answer = await ask(tr('Rename board'), [{ label: tr('Name'), value: open!.name }], tr('Rename'))
  if (!answer || !open || answer[0].trim() === open.name) return
  await pane.enqueue(async () => {
    await save()
    if (!open || !isSafe()) return toast(tr('The board is not saved yet, it stays open'))
    const name = await api.renameBoard(open.name, answer[0])
    open = { ...open, name }
    localStorage.setItem(LAST_KEY, name)
    names = await api.listBoards()
    show()
  })
}

async function deleteBoard() {
  await pane.enqueue(async () => {
    await save()
    if (!open || !isSafe()) return toast(tr('The board is not saved yet, it stays open'))
    const { name } = open
    const shelved = await api.trashBoard(name)
    open = null
    await openBoard()
    toast(tr('"{title}" is in the folder .trash of the vault', { title: name }), {
      label: tr('Undo'), run: () => run(() => pane.enqueue(async () => openBoard(await api.restoreBoard(shelved)))),
    })
  })
}

/** Writes the open board to the downloads: as a picture, or as it is, for BloBnot and Obsidian. */
const exportBoard = (kind: 'png' | 'canvas') => finish(() => pane.enqueue(async () => {
  const drawn = sheet.drawn()
  if (!open || !drawn) return null
  const bytes = kind === 'png' ? await pictureOf(drawn.copy, drawn.place) : new TextEncoder().encode(textNow())
  return api.saveExport(`${open.name}.${kind}`, bytes)
}))

function header(): HTMLElement {
  const button = (label: string, title: string, onclick: () => void) => el('button', { title, onclick }, label)
  const more = iconButton('more', tr('Board actions'), () => openMenuUnder(more, [
    ...(model.shownItems(now()).length ? [{ label: tr('Export picture (PNG)'), run: () => void exportBoard('png') },
      { label: tr('Export board file (.canvas)'), run: () => void exportBoard('canvas') }] : []),
    { label: tr('Rename…'), run: () => run(renameBoard) }, { label: tr('Delete'), run: () => run(deleteBoard) }]))
  Object.assign(parts.undo, { className: 'icon i-undo', title: `${tr('Undo')} (Ctrl+Z)`, onclick: () => step(model.undo) })
  Object.assign(parts.redo, { className: 'icon i-redo', title: `${tr('Redo')} (Ctrl+Y)`, onclick: () => step(model.redo) })
  Object.assign(parts.zoom, { className: 'icon zoom', title: tr('Show all'), onclick: sheet.fit })
  Object.assign(parts.names, { ariaLabel: tr('Boards'), onchange: () => { const { value } = parts.names; run(() => pane.enqueue(() => openBoard(value))) } })
  parts.tools.replaceChildren(more,
    button(tr('+ Text'), tr('A short text of its own (double click on the board)'), () => addText(sheet.middle())),
    button(tr('+ Note'), tr('A card of a note'), () => run(() => addNote(sheet.middle()))),
    parts.undo, parts.redo, iconButton('minus', tr('Smaller'), () => sheet.zoom(-1)), parts.zoom, iconButton('plus', tr('Larger'), () => sheet.zoom(1)))
  parts.status.textContent = ''
  return el('header', {}, el('h1', {}, tr('Boards')), parts.names,
    iconButton('plus', tr('New board'), () => run(createBoard), 'accent'), parts.tools, parts.status)
}

function onKey(e: KeyboardEvent) {
  const isElsewhere = (e.target as Element).closest?.('input, textarea, dialog') || sheet.isBusy()
  if (!e.ctrlKey || e.altKey || isElsewhere || !['KeyZ', 'KeyY'].includes(e.code)) return
  e.preventDefault()
  step(e.code === 'KeyY' || e.shiftKey ? model.redo : model.undo)
}

sheet.setUp({
  change: put,
  typed: () => { parts.status.textContent = '…'; saveSoon() },
  openNote: (path) => run(() => openNote(path)),
  relink: (id) => run(() => relink(id)),
  addText,
  nameArrow: (id) => run(() => nameArrow(id)),
  menu,
  zoomed: (zoom) => { parts.zoom.textContent = `${Math.round(zoom * 100)}%` },
})

export const boards: View = {
  name: 'boards',
  build(host) {
    isShown = true
    parts.empty.replaceChildren(el('p', {}, tr('A board holds cards of notes and short texts, with arrows between them.')),
      el('button', { className: 'accent', onclick: () => run(createBoard) }, tr('New board')))
    parts.empty.hidden = true
    host.append(header(), sheet.surface, parts.empty)
    window.addEventListener('keydown', onKey)
    show()
    run(() => pane.enqueue(() => openBoard()))
  },
  draw() { run(() => pane.enqueue(refresh)) },
  leave() {
    sheet.finish()
    window.removeEventListener('keydown', onKey)
    isShown = false
    if (!isSafe()) void pane.enqueue(save)
  },
  save,
}
