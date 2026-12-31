// The open note: its text in the editor or for reading, and its saves.
import { EditorView } from '@codemirror/view'
import * as api from './api'
import { showError, toast } from './dialogs'
import { byId, isPhone } from './dom'
import { errorText, tr } from './i18n'
import type { Change } from './marks'
import * as editor from './editor'
import * as reading from './reading'

const SAVE_DELAY_MS = 800
/** Typing without a pause is saved this often. */
const LONGEST_WAIT_MS = 5000
/** How long the next save may wait when something was changed at `since`. */
export const delayFrom = (since: number) => Math.max(0, Math.min(SAVE_DELAY_MS, since + LONGEST_WAIT_MS - Date.now()))
const RETRY_MS = 5000
/** The text beside the editor follows the typing after this pause. */
const PREVIEW_DELAY_MS = 250

/** `split` has the editor and the text for reading side by side. */
export type Mode = 'write' | 'split' | 'read'

const host = byId('writing')
const page = byId('reading')
const view = new EditorView({ parent: host })

/** The note shown now; null when there is none. */
let path: string | null = null
/** The text the vault and the editor last agreed on. */
let base = ''
/** The editor has text the vault was not given yet. */
let isDirty = false
/** Since when, or since the last try to save it. */
let dirtySince = 0
/** The vault has text that is not in its file. */
let isUnwritten = false
/** The secret note whose text was asked for. */
let revealed: string | null = null
let isHidden = false
let mode: Mode = 'write'
let previewTimer = 0
/** How the text is kept: in its file, or not yet; '' when that is not told. */
let kept: 'saved' | 'saving' | '' = ''
let isLoading = false
let timer = 0
/** On a phone the file is written while the typing goes on: its folder is slow. */
let writesLater = false
let writing: Promise<void> | null = null
let settings: api.Settings | undefined
let onSaved: (from: string, card: api.Card) => void = () => {}
let actions: Pick<reading.Actions, 'openNote' | 'openAttachment'>
/** Told whenever another text, or none, is on the screen. */
let onShown = () => {}

/** Jobs that touch the vault run one after another, in the order asked for. */
let tail: Promise<unknown> = Promise.resolve()
let waiting = 0
let onBusy = (_isBusy: boolean) => {}
/** Has it told whether there are jobs that are not done. */
export const watchQueue = (told: typeof onBusy) => { onBusy = told }
export function enqueue<T>(job: () => Promise<T>): Promise<T> {
  onBusy(++waiting > 0)
  const run = tail.then(job)
  tail = run.catch(() => {}).then(() => onBusy(--waiting > 0))
  return run
}

let onConflict = () => {}
/** Has it told that a save found another text in the file and kept that as a note. */
export const watchConflicts = (told: typeof onConflict) => { onConflict = told }

let onOpenLink = () => {}
/** Has it told that `[[` was typed. */
export const watchLinks = (told: typeof onOpenLink) => { onOpenLink = told }

export function setUp(saved: typeof onSaved, shown: typeof onShown, given: typeof actions, later = false) {
  writesLater = later
  onSaved = saved
  onShown = shown
  actions = given
}

export function setSettings(next: api.Settings) {
  const isOther = JSON.stringify(next) !== JSON.stringify(settings)
  settings = next
  if (isOther) editor.applyLooks(view, next)
}

export const currentPath = () => path
export const isSafe = () => !isDirty && !isUnwritten
/** Whether there is a text on the screen, for reading or writing. */
export const isShown = () => path !== null && !isHidden
export const isWriting = () => isShown() && mode !== 'read'
export const text = () => view.state.doc.toString()

function drawStatus() {
  const status = byId('status')
  const texts = { saved: tr('Saved'), saving: isPhone() ? '…' : tr('Saving…'), '': '' }
  status.textContent = texts[kept]
  if (!isPhone()) status.className = { saved: 'i-saved', saving: 'i-sync', '': '' }[kept]
}

function setStatus(next: typeof kept, error: api.Problem | null = null) {
  kept = next
  drawStatus()
  byId('unsaved').hidden = !error
  byId('unsaved').textContent = error ? tr('Not saved, trying again. {error}', { error: errorText(error) }) : ''
}

function changed() {
  if (isLoading) return
  if (!isDirty) dirtySince = Date.now()
  isDirty = true
  setStatus('saving')
  saveIn(delayFrom(dirtySince))
  if (mode !== 'split') return
  clearTimeout(previewTimer)
  previewTimer = window.setTimeout(() => { if (!page.hidden) render() }, PREVIEW_DELAY_MS)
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
      const { card, error, hasConflicts } = writesLater
        ? { card: await api.takeText(from, base, body), error: null, hasConflicts: false }
        : await api.saveNote(from, base, body)
      base = body
      path = card.path
      if (writesLater) void write()
      else report(error)
      onSaved(from, card)
      if (hasConflicts) onConflict()
    } catch (error) {
      // Not taken in: the editor is the only place that has this text.
      isDirty = true
      dirtySince = Date.now()
      setStatus('', { text: errorText(error), values: {} })
      saveIn(RETRY_MS)
    }
  } else if (isUnwritten) {
    const done = write()
    if (!writesLater) await done
  }
}

/** Has the vault write what it took in, and tells how that went. */
export function write(): Promise<void> {
  isUnwritten = true
  const mine = api.flush().then((hasConflicts) => {
    if (hasConflicts) onConflict()
    return null
  }, (e) => ({ text: errorText(e), values: {} })).then((error) => {
    // A later one tells about the newer text.
    if (writing !== mine) return
    writing = null
    tell(error)
  })
  writing = mine
  return mine
}

/** Tells whether the last write went through; a failed one is tried again. */
export function report(error: api.Problem | null) {
  // What the vault said may be older than a write that failed since: beside the
  // typing only a write itself tells that all is well.
  if (writing || (writesLater && isUnwritten && !error)) return
  tell(error)
}

function tell(error: api.Problem | null) {
  isUnwritten = error !== null
  if (isDirty) return
  setStatus(error || path === null ? '' : 'saved', error)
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
    if (!isSame && (isNew || mode !== 'split')) mode = settings!.openForReading && !isNew ? 'read' : 'write'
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
  view.setState(editor.stateFor(body, settings!, changed, () => onOpenLink()))
  if (keepPlace) view.dispatch({ selection: { anchor: Math.min(at, view.state.doc.length) } })
  isLoading = false
  view.scrollDOM.scrollTop = keepPlace ? top : 0
  if (!keepPlace) page.scrollTop = 0
  // The warning stays: it may be about the note shown before.
  kept = isPhone() || isUnwritten || path === null ? '' : 'saved'
  drawStatus()
}

/** Draws the text for reading; its place on the screen stays. */
function render() {
  const top = page.scrollTop
  reading.render(page, view.state.sliceDoc(), { ...actions, toggleBox })
  page.scrollTop = top
}

/** On a phone one button changes the mode, on a PC each mode has its own. */
function drawMode() {
  const host = byId('mode')
  host.hidden = isHidden
  if (!isPhone()) {
    for (const button of host.querySelectorAll('button')) button.ariaPressed = String(button.dataset.mode === mode)
    return
  }
  const isReading = mode === 'read'
  host.textContent = tr(isReading ? 'Write' : 'Read')
  host.classList.toggle('to-write', isReading)
  host.title = tr(isReading ? 'Edit (Ctrl+E)' : 'Read (Ctrl+E)')
}

export function draw() {
  const isOpen = path !== null
  byId('note-head').hidden = !isOpen
  byId('nothing').hidden = isOpen
  byId('veil').hidden = !isOpen || !isHidden
  drawMode()
  drawStatus()
  byId('tools').hidden = host.hidden = !isWriting()
  page.hidden = !isShown() || mode === 'write'
  CSS.highlights.delete('found')
  if (!page.hidden) render()
  onShown()
}

function toggleBox(index: number) {
  const line = view.state.doc.line(index + 1)
  const box = /^[\s>]*(?:[-*+]|\d+[.)])\s+\[([ xX])\]/.exec(line.text)
  if (!box) return
  const at = line.from + box[0].length - 2
  view.dispatch({ changes: { from: at, to: at + 1, insert: box[1] === ' ' ? 'x' : ' ' } })
}

export function setMode(next: Mode) {
  if (!isShown()) return
  mode = next
  draw()
  if (isWriting()) view.focus()
}
export const toggleReading = () => setMode(mode === 'read' ? 'write' : 'read')

export function find() {
  if (path === null || isHidden) return
  if (mode === 'read') setMode('write')
  editor.openFind(view)
}

/** Shows the place where a search found `text`. */
export function goTo(text: string) {
  if (isHidden) return
  if (mode === 'read') reading.mark(page, text)
  else editor.goTo(view, text)
}

/** Changes the text as typing does; `caret` is a place in it afterwards. */
export function edit(changes: Change[], caret?: number) {
  const { lineBreak } = view.state
  view.dispatch({
    changes: changes.map((c) => ({ ...c, insert: c.insert.replaceAll('\n', lineBreak) })),
    selection: caret === undefined ? undefined : { anchor: caret }, scrollIntoView: caret !== undefined, userEvent: 'input',
  })
  if (mode === 'read') draw()
}

/** Puts `insert` where the caret is, or at the end when the note is read. */
export function insert(insert: string) {
  const { from, to } = view.state.selection.main
  const end = view.state.doc.length
  if (mode === 'read') return edit([{ from: end, to: end, insert: `\n${insert}` }])
  edit([{ from, to, insert }], from + insert.length)
  view.focus()
}

/** Puts the rest of a link after the `[[` that was typed. */
export function closeLink(title: string) {
  const { head } = view.state.selection.main
  if (view.state.sliceDoc(head - 2, head) === '[[') insert(`${title}]]`)
}

/** Does something with the editor itself, as its buttons do. */
export function withEditor(job: (view: EditorView) => void) {
  if (mode === 'read') setMode('write')
  job(view)
  view.focus()
}

/** Begins a tag on a line of its own at the end. */
export function addTag() {
  withEditor(() => {
    const end = view.state.doc.length
    const start = !end || view.state.doc.lineAt(end).length === 0 ? '#' : '\n#'
    edit([{ from: end, to: end, insert: start }], end + start.length)
  })
}

export const focus = () => { if (!host.hidden) view.focus() }

// A window that closes gives the focus back to the editor, but not always the
// caret: what is typed then would go nowhere.
document.addEventListener('close', () => { if (view.hasFocus) view.focus() }, true)

if (isPhone()) byId('mode').onclick = toggleReading
byId('reveal').onclick = () => {
  revealed = path
  enqueue(() => show(path)).catch(showError)
}

export function tellConflicts(conflicts: { title: string; copy: string }[]) {
  for (const { title, copy } of conflicts) {
    toast(tr('"{title}" was also changed elsewhere — that version is kept as "{copy}"', { title, copy }))
  }
}
