// The open note: its text in the editor or for reading, and its saves.
import { EditorView } from '@codemirror/view'
import * as api from './api'
import { showError, toast } from './dialogs'
import { byId } from './dom'
import * as editor from './editor'
import * as reading from './reading'

const SAVE_DELAY_MS = 800
const RETRY_MS = 5000

const host = byId('writing')
const page = byId('reading')
const view = new EditorView({ parent: host })

/** The note shown now; null when there is none. */
let path: string | null = null
/** The text the vault and the editor last agreed on. */
let base = ''
/** The editor has text the vault was not given yet. */
let isDirty = false
/** The vault has text that is not in its file. */
let isUnwritten = false
/** The secret note whose text was asked for. */
let revealed: string | null = null
let isHidden = false
let isReading = false
let isLoading = false
let timer = 0
let settings: api.Settings
let onSaved: (from: string, card: api.Card) => void = () => {}
let openByTitle: (title: string) => void = () => {}

/** Jobs that touch the vault run one after another, in the order asked for. */
let tail: Promise<unknown> = Promise.resolve()
export function enqueue<T>(job: () => Promise<T>): Promise<T> {
  const run = tail.then(job)
  tail = run.catch(() => {})
  return run
}

export function setUp(saved: typeof onSaved, open: typeof openByTitle) {
  onSaved = saved
  openByTitle = open
}

export function setSettings(next: api.Settings) { settings = next }

export const currentPath = () => path
export const isSafe = () => !isDirty && !isUnwritten

function setStatus(text: string, error: string | null = null) {
  byId('status').textContent = text
  byId('unsaved').hidden = !error
  byId('unsaved').textContent = error ? `Не сохранено, пробую снова. ${error}` : ''
}

function changed() {
  if (isLoading) return
  isDirty = true
  setStatus('…')
  saveIn(SAVE_DELAY_MS)
}

function saveIn(delay: number) {
  clearTimeout(timer)
  timer = window.setTimeout(() => { void enqueue(save) }, delay)
}

/** Gives the typed text to the vault and has it written. Run it in the queue. */
export async function save() {
  clearTimeout(timer)
  if (path !== null && isDirty) {
    const from = path
    const body = view.state.sliceDoc()
    isDirty = false
    try {
      const { card, error } = await api.saveNote(from, base, body)
      base = body
      path = card.path
      report(error)
      onSaved(from, card)
    } catch (error) {
      // Not taken in: the editor is the only place that has this text.
      isDirty = true
      setStatus('', String(error))
      saveIn(RETRY_MS)
    }
  } else if (isUnwritten) {
    report(await api.flush().then(() => null, String))
  }
}

/** Tells whether the last write went through; a failed one is tried again. */
export function report(error: string | null) {
  isUnwritten = error !== null
  if (isDirty) return
  setStatus(error || path === null ? '' : 'Сохранено', error)
  if (error) saveIn(RETRY_MS)
}

/** No typing while the note is renamed, moved or left. */
export async function hold<T>(job: () => Promise<T>): Promise<T> {
  const hadFocus = view.hasFocus
  host.inert = true
  try {
    return await job()
  } finally {
    host.inert = false
    if (hadFocus) view.focus()
  }
}

/** The open note has another path now, but goes on being edited. */
export function follow(next: string | null) {
  if (path === null || next === null) return
  if (revealed === path) revealed = next
  path = next
}

/**
 * Shows the note at `next` as the vault has it now. Text that could not be
 * handed over stays on the screen instead; gives false then.
 */
export async function show(next: string | null, isNew = false): Promise<boolean> {
  if (isDirty) return next === path
  const isSame = next === path
  if (next === null) {
    path = null
    revealed = null
    load('')
  } else {
    if (next !== revealed) revealed = null
    const text = await api.readNote(next, next === revealed)
    // Typed while the text was on its way: that is saved over `base` as usual.
    if (isDirty) return isSame
    const hides = text.isSecret && next !== revealed
    if (isSame && text.body === base && hides === isHidden) return true
    path = next
    isHidden = hides
    if (!isSame) isReading = settings.openForReading && !isNew
    load(text.body, isSame)
  }
  draw()
  return true
}

function load(body: string, keepPlace = false) {
  const top = view.scrollDOM.scrollTop
  const at = view.state.selection.main.head
  base = body
  isLoading = true
  view.setState(editor.stateFor(body, settings.lineNumbers, changed))
  if (keepPlace) view.dispatch({ selection: { anchor: Math.min(at, view.state.doc.length) } })
  isLoading = false
  view.scrollDOM.scrollTop = keepPlace ? top : 0
  if (!keepPlace) page.scrollTop = 0
  // The warning stays: it may be about the note shown before.
  byId('status').textContent = ''
}

function draw() {
  const isOpen = path !== null
  byId('note-head').hidden = !isOpen
  byId('nothing').hidden = isOpen
  byId('veil').hidden = !isOpen || !isHidden
  byId('mode').hidden = isHidden
  byId('mode').textContent = isReading ? 'Писать' : 'Читать'
  byId('mode').title = `${isReading ? 'Писать' : 'Читать'} (Ctrl+E)`
  host.hidden = !isOpen || isHidden || isReading
  page.hidden = !isOpen || isHidden || !isReading
  CSS.highlights.delete('found')
  if (!page.hidden) reading.render(page, view.state.sliceDoc(), { openNote: openByTitle, toggleBox })
}

function toggleBox(index: number) {
  const line = view.state.doc.line(index + 1)
  const box = /^[\s>]*(?:[-*+]|\d+[.)])\s+\[([ xX])\]/.exec(line.text)
  if (!box) return
  const at = line.from + box[0].length - 2
  view.dispatch({ changes: { from: at, to: at + 1, insert: box[1] === ' ' ? 'x' : ' ' } })
}

export function toggleReading() {
  if (path === null || isHidden) return
  isReading = !isReading
  draw()
  if (!isReading) view.focus()
}

export function find() {
  if (path === null || isHidden) return
  if (isReading) toggleReading()
  editor.openFind(view)
}

/** Shows the place where a search found `text`. */
export function goTo(text: string) {
  if (isHidden) return
  if (isReading) reading.mark(page, text)
  else editor.goTo(view, text)
}

export const focus = () => { if (!host.hidden) view.focus() }

byId('mode').onclick = toggleReading
byId('reveal').onclick = () => {
  revealed = path
  enqueue(() => show(path)).catch(showError)
}

export function tellConflicts(conflicts: { title: string; copy: string }[]) {
  for (const { title, copy } of conflicts) {
    toast(`«${title}» изменилась и в другом месте. Тот текст сохранён как «${copy}».`)
  }
}
