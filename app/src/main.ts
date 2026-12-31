import { getCurrentWindow } from '@tauri-apps/api/window'
import * as api from './api'
import { listenForFiles, openAttachment } from './attach'
import * as boardview from './boardview'
import { openCalculator } from './calculator'
import { type Item, ask, confirmed, openColours, openMenu, openMenuUnder, showError, toast } from './dialogs'
import { byId } from './dom'
import { backUp, isBackingUp } from './exports'
import { drawFoot, watchTags } from './foot'
import * as gate from './gate'
import { graph } from './graphview'
import * as head from './head'
import { tasksView } from './hot'
import { setLanguage, tr } from './i18n'
import * as list from './list'
import { noteItems } from './notemenu'
import { overview } from './overview'
import * as pane from './pane'
import * as rail from './rail'
import { watchReminders } from './reminders'
import { chooseNote } from './search'
import { openSettings } from './settings'
import { openShelf } from './shelf'
import { change, close, openByTitle, openNote, redraw, relocate, reload, reopen, run, screen, select } from './state'
import * as state from './state'
import { table } from './tableview'
import { FOLDER_COLOURS } from './theme'
import { drawToolbar, linkNote } from './toolbar'
import * as views from './views'

const RELOAD_AFTER_AWAY_MS = 10_000

/** The note last scrolled to in the list. */
let pointed: string | null = null
let vault = ''

function draw(isOtherLanguage: boolean) {
  if (isOtherLanguage) {
    drawToolbar()
    views.rebuild()
  }
  byId<HTMLInputElement>('query').placeholder = byId('query').ariaLabel = tr('Search notes…')
  rail.draw(places)
  drawList()
  list.markCurrent(screen.tabs.current, screen.tabs.current !== pointed)
  pointed = screen.tabs.current
  head.drawHead()
  drawFoot()
  views.draw()
}

/** Lists the notes, and looks again for the words that are searched. */
function drawList() {
  list.drawNotes(actions)
  if (byId<HTMLInputElement>('query').value) list.look(() => list.drawNotes(actions))
}

let isListShown = true
/** Shows the notes, with their list or without it. */
function showNotes(withList = true) {
  isListShown = withList
  views.show(null)
  byId('list').hidden = !withList
}

async function newNote(template: string | null = null, folder = '') {
  await change(() => (template === null ? api.createNote(tr('New note'), folder)
    : api.useTemplate(template, tr('New note'), folder)), true)
  // Else the new note is not among those that are listed.
  list.lookFor('')
  const title = byId<HTMLInputElement>('title')
  title.focus()
  title.select()
}

/** A new note at once, or a choice of templates when there are some. */
async function chooseTemplate() {
  const templates = await pane.enqueue(api.templates)
  if (!templates.length) return newNote()
  openMenuUnder(byId('new-note'), [{ label: tr('Blank note'), run: () => run(newNote) },
    ...templates.map((title) => ({ label: title, run: () => run(() => newNote(title)) }))])
}

function folderItems(name: string, x: number, y: number): Item[] {
  const at = screen.folders.findIndex((f) => f.name === name)
  const move = (label: string, to: number): Item[] =>
    to < 0 || to >= screen.folders.length ? [] : [{ label: tr(label), run: () => run(() => change(() => api.moveFolder(at, to))) }]
  return [
    { label: tr('Add note'), run: () => { list.unfold(name); run(() => newNote(null, name)) } },
    { label: tr('Rename…'), run: () => run(() => renameFolder(name)) },
    { label: tr('Colour…'), run: () => openColours(x, y, FOLDER_COLOURS, (colour) => run(() => change(() => api.setFolderColour(name, colour)))) },
    ...move('Move up', at - 1), ...move('Move down', at + 1),
    { label: tr('Delete…'), run: () => run(() => deleteFolder(name)) },
  ]
}

const actions: list.Actions = {
  select,
  noteMenu: (card, x, y) => openMenu(x, y, noteItems(card, x, y)),
  folderMenu: (name, x, y) => openMenu(x, y, folderItems(name, x, y)),
}

const places: rail.Actions = {
  notes: () => showNotes(views.shownName() ? isListShown : !isListShown),
  places: [
    { label: 'Hot tasks', sign: 'fire', view: tasksView }, { label: 'Dashboard', sign: 'dashboard', view: overview },
    { label: 'Table', sign: 'table', view: table }, { label: 'Boards', sign: 'boards', view: boardview.boards },
  ],
  tools: [
    { label: 'Refresh', sign: 'refresh', tip: 'Refresh from disk (Ctrl+R)', id: 'refresh', run: () => run(refresh) },
    { label: 'Quick switcher', sign: 'bolt', tip: 'Quick switcher (Ctrl+P)', id: 'open-search', run: () => run(search) },
    { label: 'Graph', sign: 'graph', view: graph },
    { label: 'Settings', sign: 'settings', id: 'settings', run: () => openSettings(storage) },
    { label: 'More', sign: 'dots', id: 'more', run: (button) => openMenuUnder(button, [
      { label: tr('Calculator'), run: openCalculator },
      { label: tr('Trash'), run: () => run(() => openShelf('trash')) },
      { label: `${tr('Focus mode')} (Ctrl+.)`, run: toggleFocus },
      { label: `${tr('Fullscreen')} (F11)`, run: () => run(toggleFullscreen) },
    ]) },
  ],
}

async function newFolder() {
  const answer = await ask(tr('New folder'), [{ label: tr('Folder name') }], tr('Create'))
  if (answer?.[0].trim()) await change(() => api.createFolder(answer[0]))
}

async function renameFolder(name: string) {
  const answer = await ask(tr('Rename'), [{ label: tr('Folder name'), value: name }], tr('Rename'))
  if (!answer) return
  list.renamed(name, answer[0].trim())
  await relocate(() => api.renameFolder(name, answer[0]))
}

async function deleteFolder(name: string) {
  const isSure = await confirmed(tr('Delete folder "{project}"?', { project: name }),
    tr('Its notes go to the archive, other files to the folder .trash in the vault.'), tr('Delete folder'))
  if (isSure) await change(() => api.deleteFolder(name))
}

async function search() {
  if (document.querySelector('dialog')) return
  const choice = await chooseNote()
  if (!choice) return
  await openNote(choice.path)
  if (choice.text) pane.goTo(choice.text)
}

function cycleTabs(step: number) {
  const { open, current: path } = screen.tabs
  if (open.length < 2 || path === null) return
  select(open[(open.indexOf(path) + step + open.length) % open.length])
}

let isRefreshing = false
/** Reads the folder again, as another PC may have changed it. */
async function refresh() {
  if (isRefreshing) return
  isRefreshing = true
  try {
    await reload()
    toast(tr('Notes refreshed'))
  } finally { isRefreshing = false }
}

function toggleFocus() {
  views.show(null)
  head.setFocused(!head.isFocused())
}

async function toggleFullscreen() {
  const win = getCurrentWindow()
  await win.setFullscreen(!(await win.isFullscreen()))
}

const SHORTCUTS: Record<string, () => void> = {
  KeyP: () => run(search),
  KeyN: () => run(newNote),
  KeyR: () => run(refresh),
  KeyE: () => { if (!views.shownName()) pane.toggleReading() },
  KeyF: () => { if (!views.shownName()) pane.find() },
  KeyK: () => { if (!views.shownName() && pane.isWriting()) run(linkNote) },
  KeyW: () => { if (screen.tabs.current && !views.shownName()) close(screen.tabs.current) },
  Period: toggleFocus,
  Tab: () => cycleTabs(1),
}

function onKey(e: KeyboardEvent) {
  // The page itself must never be loaded anew: that would drop typed text.
  if (e.code === 'F5') e.preventDefault()
  if (e.code === 'F11') {
    e.preventDefault()
    if (!e.repeat) run(toggleFullscreen)
  }
  const isOpen = !byId('shell').hidden && !document.querySelector('dialog')
  if (e.code === 'Escape' && isOpen && head.isFocused() && !document.querySelector('.menu, .cm-search')) head.setFocused(false)
  if (!e.ctrlKey || e.altKey || !(e.code in SHORTCUTS)) return
  e.preventDefault()
  e.stopPropagation()
  if (!isOpen) return
  if (e.shiftKey) { if (e.code === 'Tab') cycleTabs(-1) } else SHORTCUTS[e.code]()
}

function listen() {
  // Before the editor, which has keys of its own.
  window.addEventListener('keydown', onKey, { capture: true })
  // The menu of the browser offers to reload the page.
  document.addEventListener('contextmenu', (e) => {
    const isText = (e.target as Element).closest('input, textarea, .cm-content') || getSelection()?.toString()
    if (!isText) e.preventDefault()
  })
  const query = byId<HTMLInputElement>('query')
  query.oninput = () => list.look(() => list.drawNotes(actions))
  query.onkeydown = (e) => { if (e.key === 'Escape') list.lookFor('') }
  byId('clear-query').onclick = () => { list.lookFor(''); query.focus() }
  byId('new-note').onclick = () => run(chooseTemplate)
  byId('new-folder').onclick = () => run(newFolder)
  byId('archive').onclick = () => run(() => openShelf('archive'))
  byId('sort').onclick = () => openMenuUnder(byId('sort'), list.sorts().map(({ key, label, isOn }) =>
    ({ label, isOn, run: () => { list.setSort(key); redraw() } })))
  head.listen(() => vault)
  watchTags((tag) => { head.setFocused(false); showNotes(); list.lookFor(`#${tag}`) })
  let leftAt = 0
  window.addEventListener('blur', () => { leftAt = Date.now() })
  window.addEventListener('focus', () => {
    if (screen && leftAt && Date.now() - leftAt >= RELOAD_AFTER_AWAY_MS) run(reload)
  })
}

/** The window closes only once the typed text is in its file. */
async function guardClose() {
  const win = getCurrentWindow()
  await win.onCloseRequested(async (event) => {
    event.preventDefault()
    await pane.enqueue(async () => { await pane.save(); await boardview.save() })
    // A reminder is no answer to this question, it only stands on the screen.
    const isAsked = document.querySelector('dialog.ask:not(.due)') !== null
    if (!(pane.isSafe() && boardview.isSafe()) && (isAsked || !(await confirmed(tr('Close without saving?'),
      tr('The last changes to your notes are not saved yet.'), tr('Close anyway'))))) return
    if (isBackingUp() && (isAsked || !(await confirmed(tr('The backup is not finished'),
      tr('If the program is closed now, there will be no backup.'), tr('Close anyway'))))) return
    await win.destroy()
  })
}

/** Everything starts anew with the notes of another folder. */
async function chooseOther() {
  if (await gate.chooseFolder()) location.reload()
}

async function leaveForOther() {
  await pane.enqueue(async () => { await pane.save(); await boardview.save() })
  if (pane.isSafe() && boardview.isSafe()) await chooseOther()
  else toast(tr('The last changes to your notes are not saved yet.'))
}

const storage = [
  { label: 'Backup', note: 'Saves the whole vault as one .zip file.', button: 'Backup vault (.zip)', run: () => backUp() },
  { label: 'Folder of the notes', note: '', button: 'Choose another folder', run: leaveForOther },
]

async function start() {
  try { await enter() } catch (error) {
    gate.showFailure(error, () => { void start() }, () => { chooseOther().catch(showError) })
  }
}

async function enter() {
  let now = await api.start()
  if (now.isLocked) {
    await gate.askPassword()
    now = await api.start()
  }
  if (!now.hasVault) {
    await gate.askForFolder(gate.chooseFolder, '', tr('Choose the folder of your notes, for example on Google Drive.'), tr('An empty folder will do to begin with.'))
    now = await api.start()
  }
  if (now.needsBackup) await gate.backUpFirst(now.vault!, chooseOther)
  gate.showWaiting()
  await reopen()
  vault = storage[1].note = now.vault!
  byId('gate').hidden = true
  byId('shell').hidden = false
  watchReminders()
}

state.setUp({
  draw, showPane: () => views.show(null),
  open: (path) => state.changeTabs(() => api.selectNote(path)),
  shownPath: () => screen.tabs.current,
})
views.setUp((view) => {
  byId('list').hidden = view !== null || !isListShown
  byId('pane').hidden = view !== null
  if (view) head.setFocused(false)
  if (screen) rail.draw(places)
})
pane.setUp(state.replaceCard, () => { if (screen) drawFoot() }, { openNote: (title) => run(() => openByTitle(title)), openAttachment })
setLanguage('system')
drawToolbar()
listen()
listenForFiles()
run(guardClose)
void start()
