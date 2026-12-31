// What the window shows, and the ways to change it.
import * as api from './api'
import { confirmed, showError, toast } from './dialogs'
import { errorText, setLanguage, tr } from './i18n'
import * as pane from './pane'
import { applyTheme } from './theme'
import * as views from './views'

export let screen: api.Screen
/** Files the user was told about already. */
let toldSkipped = ''
let toldHot = ''

/** What is not the same in the window of a PC and on the pages of a phone. */
export interface Shell {
  draw: (isOtherLanguage: boolean) => void
  /** Brings the place of the open note to the front. */
  showPane: () => void
  open: (path: string) => Promise<void>
  /** The note that is on the screen, or to be there. */
  shownPath: () => string | null
}
let shell: Shell
export const setUp = (given: Shell) => { shell = given }

export const current = () => screen.notes.find((card) => card.path === screen.tabs.current)
export const run = (job: () => Promise<unknown>) => { job().catch(showError) }
export const redraw = () => shell.draw(false)

export async function apply(next: api.Screen, isNew = false) {
  screen = next
  const isOther = setLanguage(next.settings.language)
  applyTheme(next.settings)
  pane.setSettings(next.settings)
  pane.tellConflicts(next.conflicts)
  pane.report(next.saveError)
  const skipped = next.skipped.join(', ')
  if (skipped && skipped !== toldSkipped) {
    toast(tr('Could not read {count} notes: {names}', { count: next.skipped.length, names: skipped }))
  }
  toldSkipped = skipped
  tellHot(next.hot)
  if (next.boardError) toast(tr('Its cards on the boards could not be changed: {error}', { error: errorText(next.boardError) }))
  if (isNew) shell.showPane()
  await showCurrent(isNew)
  if (isOther) pane.draw()
  shell.draw(isOther)
}

/** Tells once why the hot tasks could not be loaded or saved. */
function tellHot({ error }: api.Hot) {
  const text = error ? errorText(error) : ''
  if (text && text !== toldHot) toast(tr('Could not save hot tasks: {error}', { error: text }))
  toldHot = text
}

/** Shows the current note, or goes back to the one whose text is not safe yet. */
export async function showCurrent(isNew = false) {
  if (await pane.show(shell.shownPath(), isNew)) return
  toast(tr('The text is not saved yet, the note stays open'))
  const path = pane.currentPath()
  if (path && screen.notes.some((card) => card.path === path)) {
    screen.tabs = await api.selectNote(path)
  }
}

/** Saves what is typed, does `job`, then shows the vault as it is after it. */
export function change(job: () => Promise<api.Screen>, isNew = false) {
  return pane.enqueue(() => pane.hold(async () => {
    await pane.save()
    await views.save()
    await apply(await job(), isNew)
  }))
}

/** `change` that may give the open note another path. */
export function relocate(job: () => Promise<api.Screen>) {
  return change(async () => {
    const isShown = pane.currentPath() === screen.tabs.current
    const next = await job()
    if (isShown) pane.follow(next.tabs.current)
    return next
  })
}

export function changeTabs(job: () => Promise<api.Tabs>) {
  return pane.enqueue(() => pane.hold(async () => {
    await pane.save()
    screen.tabs = await job()
    await showCurrent()
    redraw()
  }))
}

export function changeHot(job: () => Promise<api.Hot>) {
  return pane.enqueue(async () => {
    try {
      screen.hot = await job()
      tellHot(screen.hot)
    } finally {
      // After a failure too: a box that was ticked goes back.
      redraw()
    }
  })
}

export const openNote = (path: string) => {
  shell.showPane()
  return shell.open(path)
}
export const select = (path: string) => run(() => openNote(path))
export const close = (path: string) => run(() => changeTabs(() => api.closeTab(path)))

export function reload() {
  // Typing may go on: a note read meanwhile does not replace typed text.
  return pane.enqueue(async () => {
    await pane.save()
    await apply(await api.reload())
  })
}

/** The card of a note that was just saved; it may have another path now. */
export function replaceCard(from: string, card: api.Card) {
  const at = screen.notes.findIndex((c) => c.path === from)
  // It was gone and had to be made again: the tabs do not have it yet.
  if (at < 0) return run(() => pane.enqueue(reopen))
  screen.notes = screen.notes.with(at, card)
  redraw()
}

export const reopen = async () => apply(await api.openVault())
/** The copy a save has made is told and shown at once. */
pane.watchConflicts(() => run(() => pane.enqueue(async () => {
  await pane.save()
  await reopen()
})))

export function byTitle(title: string) {
  const wanted = title.toLowerCase()
  return screen.notes.find((card) => card.title.toLowerCase() === wanted)
}

export async function openByTitle(title: string) {
  const card = byTitle(title)
  if (card) return openNote(card.path)
  if (await confirmed(tr('There is no note "{title}" yet', { title }), tr('Create it?'), tr('Create'))) {
    await change(() => api.createNote(title, current()?.folder ?? ''), true)
  }
}
