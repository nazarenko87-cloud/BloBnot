import { getCurrentWindow } from '@tauri-apps/api/window'
import * as api from './api'
import { type Item, ask, confirmed, openMenu, openMenuUnder, showError, toast } from './dialogs'
import { byId } from './dom'
import * as gate from './gate'
import * as list from './list'
import * as pane from './pane'
import { chooseNote } from './search'
import { applyTheme } from './theme'

const RELOAD_AFTER_AWAY_MS = 10_000

let screen: api.Screen
let scope: list.Scope = { kind: 'all' }
/** Files the user was told about already. */
let toldSkipped = ''

const current = () => screen.notes.find((card) => card.path === screen.tabs.current)

const run = (job: () => Promise<unknown>) => { job().catch(showError) }

function draw() {
  scope = list.validScope(scope, screen)
  list.drawFolders(screen, scope, actions)
  list.drawCards(screen, scope, actions)
  drawHead()
}

function drawHead() {
  list.drawTabs(screen, select, close)
  const title = byId<HTMLInputElement>('title')
  if (document.activeElement !== title) title.value = current()?.title ?? ''
}

async function apply(next: api.Screen, isNew = false) {
  screen = next
  applyTheme(next.settings)
  pane.setSettings(next.settings)
  pane.tellConflicts(next.conflicts)
  pane.report(next.saveError)
  const skipped = next.skipped.join(', ')
  if (skipped && skipped !== toldSkipped) toast(`Не удалось прочитать: ${skipped}`)
  toldSkipped = skipped
  await showCurrent(isNew)
  draw()
}

/** Shows the current note, or goes back to the one whose text is not safe yet. */
async function showCurrent(isNew = false) {
  if (await pane.show(screen.tabs.current, isNew)) return
  showError('Текст ещё не сохранён, заметка остаётся открытой')
  const path = pane.currentPath()
  if (path && screen.notes.some((card) => card.path === path)) {
    screen.tabs = await api.selectNote(path)
  }
}

/** Saves what is typed, does `job`, then shows the vault as it is after it. */
function change(job: () => Promise<api.Screen>, isNew = false) {
  return pane.enqueue(() => pane.hold(async () => {
    await pane.save()
    await apply(await job(), isNew)
  }))
}

/** `change` that may give the open note another path. */
function relocate(job: () => Promise<api.Screen>) {
  return change(async () => {
    const isShown = pane.currentPath() === screen.tabs.current
    const next = await job()
    if (isShown) pane.follow(next.tabs.current)
    return next
  })
}

function changeTabs(job: () => Promise<api.Tabs>) {
  return pane.enqueue(() => pane.hold(async () => {
    await pane.save()
    screen.tabs = await job()
    await showCurrent()
    drawHead()
    list.markCurrent(screen.tabs.current, true)
  }))
}

function select(path: string) { run(() => changeTabs(() => api.selectNote(path))) }
function close(path: string) { run(() => changeTabs(() => api.closeTab(path))) }

function reload() {
  // Typing may go on: a note read meanwhile does not replace typed text.
  return pane.enqueue(async () => {
    await pane.save()
    await apply(await api.reload())
  })
}

async function newNote() {
  const folder = scope.kind === 'folder' ? scope.name : ''
  await change(() => api.createNote('Новая заметка', folder), true)
  const title = byId<HTMLInputElement>('title')
  title.focus()
  title.select()
}

async function rename(path: string, title: string) {
  await relocate(() => api.renameNote(path, title))
}

async function moveNote(card: api.Card, x: number, y: number) {
  const to = (name: string, label: string): Item =>
    ({ label, isOn: card.folder === name, run: () => run(() => relocate(() => api.moveNote(card.path, name))) })
  openMenu(x, y, [to('', 'Без папки'), ...screen.folders.map((f) => to(f.name, f.name))])
}

async function deleteNote(card: api.Card) {
  let shelved = ''
  await change(async () => {
    const [title, next] = await api.deleteNote(card.path)
    shelved = title
    return next
  })
  toast(`«${card.title}» в корзине`, {
    label: 'Вернуть', run: () => run(() => change(() => api.undoDelete(shelved))),
  })
}

function noteItems(card: api.Card, x: number, y: number): Item[] {
  return [
    { label: card.isPinned ? 'Открепить' : 'Закрепить', run: () => run(() => change(() => api.togglePin(card.title))) },
    { label: 'Переименовать…', run: () => run(async () => {
      const answer = await ask('Название заметки', [{ label: 'Название', value: card.title }], 'Переименовать')
      if (answer) await rename(card.path, answer[0])
    }) },
    { label: 'Перенести в папку…', run: () => run(() => moveNote(card, x, y)) },
    { label: 'Удалить в корзину', run: () => run(() => deleteNote(card)) },
  ]
}

const actions: list.Actions = {
  select,
  setScope: (next) => { scope = next; draw() },
  noteMenu: (card, x, y) => openMenu(x, y, noteItems(card, x, y)),
  folderMenu: (name, x, y) => openMenu(x, y, [
    { label: 'Переименовать…', run: () => run(() => renameFolder(name)) },
    { label: 'Удалить…', run: () => run(() => deleteFolder(name)) },
  ]),
  newFolder: () => run(async () => {
    const answer = await ask('Новая папка', [{ label: 'Название' }], 'Создать')
    if (answer?.[0].trim()) await change(() => api.createFolder(answer[0]))
  }),
  openSettings: () => {
    openMenuUnder(document.querySelector<HTMLElement>('#folders .settings')!, gate.settingsItems(run, replaceVault))
  },
}

async function renameFolder(name: string) {
  const answer = await ask('Название папки', [{ label: 'Название', value: name }], 'Переименовать')
  if (!answer) return
  const wasOpen = scope.kind === 'folder' && scope.name === name
  await relocate(() => api.renameFolder(name, answer[0]))
  const renamed = screen.folders.find((f) => f.name === answer[0].trim())
  if (wasOpen && renamed) actions.setScope({ kind: 'folder', name: renamed.name })
}

async function deleteFolder(name: string) {
  const isSure = await confirmed(`Удалить папку «${name}»?`, 'Её заметки уйдут в архив, не в корзину.', 'Удалить папку')
  if (isSure) await change(() => api.deleteFolder(name))
}

async function openByTitle(title: string) {
  const wanted = title.toLowerCase()
  const card = screen.notes.find((c) => c.title.toLowerCase() === wanted)
  if (card) return select(card.path)
  if (await confirmed(`Заметки «${title}» ещё нет`, 'Создать её?', 'Создать')) {
    await change(() => api.createNote(title, current()?.folder ?? ''), true)
  }
}

async function search() {
  if (document.querySelector('dialog')) return
  const choice = await chooseNote()
  if (!choice) return
  await changeTabs(() => api.selectNote(choice.path))
  if (choice.text) pane.goTo(choice.text)
}

function cycleTabs(step: number) {
  const { open, current: path } = screen.tabs
  if (open.length < 2 || path === null) return
  select(open[(open.indexOf(path) + step + open.length) % open.length])
}

const SHORTCUTS: Record<string, () => void> = {
  KeyP: () => run(search),
  KeyN: () => run(newNote),
  KeyR: () => run(reload),
  KeyE: pane.toggleReading,
  KeyF: pane.find,
  KeyW: () => { if (screen.tabs.current) close(screen.tabs.current) },
  Tab: () => cycleTabs(1),
}

function onKey(e: KeyboardEvent) {
  // The page itself must never be loaded anew: that would drop typed text.
  if (e.code === 'F5') e.preventDefault()
  const isOpen = !byId('shell').hidden && !document.querySelector('dialog')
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
    const isText = (e.target as Element).closest('input, .cm-content') || getSelection()?.toString()
    if (!isText) e.preventDefault()
  })
  byId('open-search').onclick = () => run(search)
  byId('new-note').onclick = () => run(newNote)
  byId('sort').onclick = () => openMenuUnder(byId('sort'), list.sorts().map(({ key, label, isOn }) =>
    ({ label, isOn, run: () => { list.setSort(key); draw() } })))
  byId('note-menu').onclick = () => {
    const card = current()
    const place = byId('note-menu').getBoundingClientRect()
    if (card) openMenuUnder(byId('note-menu'), noteItems(card, place.left, place.bottom))
  }
  const title = byId<HTMLInputElement>('title')
  title.onkeydown = (e) => {
    if (e.key === 'Escape') title.value = current()?.title ?? ''
    if (e.key === 'Escape' || e.key === 'Enter') { title.blur(); pane.focus() }
  }
  title.onchange = () => {
    const path = pane.currentPath()
    if (path) run(() => rename(path, title.value).finally(drawHead))
  }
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
    await pane.enqueue(pane.save)
    const isSure = pane.isSafe() || document.querySelector('dialog') === null &&
      await confirmed('Текст не сохранён', 'Последние правки не записались в файл. Если закрыть программу, они пропадут.', 'Закрыть без них')
    if (isSure) await win.destroy()
  })
}

const replaceVault = (copy: () => Promise<void>) => change(async () => {
  await copy()
  return api.openVault()
})

async function reopen() {
  await apply(await api.openVault())
}

async function start() {
  try { await enter() } catch (error) { gate.showFailure(error, () => { void start() }) }
}

async function enter() {
  const state = await api.start()
  if (state.isLocked) await gate.askPassword()
  if (!state.hasCopy) await gate.askForCopy(state.suggested)
  await reopen()
  byId('gate').hidden = true
  byId('shell').hidden = false
}

pane.setUp((from, card) => {
  const at = screen.notes.findIndex((c) => c.path === from)
  // It was gone and had to be made again: the tabs do not have it yet.
  if (at < 0) return run(() => pane.enqueue(reopen))
  screen.notes = screen.notes.with(at, card)
  list.drawCards(screen, scope, actions)
}, (title) => run(() => openByTitle(title)))
listen()
run(guardClose)
void start()
