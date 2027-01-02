// The program on a phone. One page is on the screen at a time: the notes, one
// of them, a new one, or one of the views.
import { onBackButtonPress } from '@tauri-apps/api/app'
import * as api from './api'
import { openSheet, showError, toast } from './dialogs'
import { byId } from './dom'
import { drawFoot } from './foot'
import { askPassword, showFailure, showWaiting } from './gate'
import { clock, errorText, setLanguage, tr } from './i18n'
import { noteItems } from './notemenu'
import * as pane from './pane'
import { openDrawer } from './phonedrawer'
import { askForFolder, chooseFolder } from './phonegate'
import * as home from './phonehome'
import * as quick from './phonequick'
import { copy } from './reading'
import { watchReminders } from './reminders'
import * as state from './state'
import { current, run, screen } from './state'
import { drawToolbar } from './toolbar'
import * as views from './views'

const REFRESH_AFTER_AWAY_MS = 10_000
const PULL_PX = 80

/** The page of a note is on the screen. */
let isNoteOpen = false
/** The note asked for, until it is on its page. */
let opening: string | null = null
/** The note of the page; null for whichever is shown next. */
let wanted: string | null = null
let refreshing: Promise<void> | null = null
let isBusy = false
/** How far the reading has come; null when that was not told yet. */
let progress: api.Progress | null = null
/** When the folder was read last. */
let readAt: Date | null = null

function layout() {
  const page = quick.isOpen() ? 'quick' : isNoteOpen ? 'pane' : views.shownName() ? 'place' : 'home'
  const isOther = byId(page).hidden
  for (const id of ['quick', 'pane', 'place', 'home']) byId(id).hidden = id !== page
  if (isOther) home.draw()
}

function draw(isOtherLanguage: boolean) {
  if (isOtherLanguage) {
    drawToolbar()
    views.rebuild()
  }
  home.draw()
  const card = opening === null ? current() : screen.notes.find((other) => other.path === opening)
  byId('title').textContent = card ? `${card.glyph ?? ''} ${card.title}`.trim() : ''
  drawFoot()
  views.draw()
}

function showNotePage() {
  wanted = null
  isNoteOpen = true
  layout()
}

/** The note for the page. One that went away takes its page with it. */
function shownPath(): string | null {
  if (!isNoteOpen) return null
  if (opening !== null) return pane.currentPath()
  const path = screen.tabs.current
  if (path !== null && (wanted === null || path === wanted || path === pane.currentPath())) return (wanted = path)
  isNoteOpen = false
  layout()
  return null
}

/** Shows a note as it was read last, then again when its file was looked at. */
async function open(path: string) {
  opening = path
  state.redraw()
  try {
    await pane.enqueue(async () => {
      await pane.save()
      screen.tabs = await api.showNote(path)
      wanted = path
      opening = null
      await state.showCurrent()
      state.redraw()
    })
  } finally { opening = null }
  api.catchUp(path).then(takeOver).catch((error) => tellStale(error))
}

/** Shows what the vault has now, after work that went on beside the page. */
const takeOver = () => pane.enqueue(async () => {
  await pane.save()
  await state.reopen()
  home.look()
})

function tellStale(error: unknown) {
  byId('stale').hidden = error === null
  if (error === null) return
  const again = document.createElement('button')
  again.textContent = tr('Try again')
  again.onclick = () => { void refresh() }
  byId('stale').replaceChildren(errorText(error), again)
}

const drawBusy = () => {
  byId('busy').hidden = !isBusy && !refreshing
  byId<HTMLButtonElement>('refresh').disabled = refreshing !== null
  const isKnown = refreshing !== null && progress !== null
  byId('busy').classList.toggle('known', isKnown)
  if (isKnown) byId('busy').style.setProperty('--done', String(partDone(progress!)))
  const text = refreshing ? readingText() : readAt && tr('Updated at {time}', { time: clock(readAt) })
  byId('sync').hidden = !text
  byId('sync').textContent = text
}

/** Looking through the folders is the first half. */
const partDone = ({ step, done, total }: api.Progress) => ((step === 'notes' ? 1 : 0) + done / total) / 2

function readingText(): string {
  if (!progress) return tr('Looking for changes…')
  const { step, done, total } = progress
  return tr(step === 'folders' ? 'Looking for changes: folder {done} of {total}' : 'Reading notes: {done} of {total}', { done, total })
}

function hearProgress(next: api.Progress) {
  progress = next
  drawBusy()
  const waiting = document.querySelector('#gate .waiting')
  if (waiting) waiting.textContent = readingText()
}

/** Reads the folder again. That can take long, so the pages go on meanwhile. */
function refresh(): Promise<void> {
  if (!refreshing) progress = null
  refreshing ??= pane.enqueue(pane.save).then(api.refresh).then(takeOver).then(() => { readAt = new Date(); tellStale(null) }, tellStale).finally(() => {
    refreshing = null
    drawBusy()
  })
  drawBusy()
  return refreshing
}

async function leaveNote() {
  isNoteOpen = false
  layout()
  const isLeft = await pane.enqueue(async () => {
    await pane.save()
    // Another one was opened meanwhile.
    return isNoteOpen || pane.show(null)
  })
  byId('print').replaceChildren()
  if (isLeft) return
  // Its page is the only place that has the text.
  toast(tr('The text is not saved yet, the note stays open'))
  wanted = pane.currentPath()
  isNoteOpen = true
  layout()
}

/** One step back, as the button of the phone does. */
function back() {
  const box = [...document.querySelectorAll<HTMLElement>('.menu:popover-open')].at(-1)
  const dialog = [...document.querySelectorAll<HTMLDialogElement>('dialog[open]')].at(-1)
  if (box) box.hidePopover()
  else if (dialog) dialog.close()
  else if (byId('shell').hidden) run(api.leave)
  else if (quick.isOpen()) run(quick.finish)
  else if (isNoteOpen) run(leaveNote)
  else if (views.shownName()) views.show(null)
  else if (!home.clear()) run(api.leave)
}

function openNoteMenu() {
  const card = current()
  if (!card) return
  void openSheet([
    ...(pane.isShown() ? [{ label: tr('Find in note'), run: pane.find }] : []),
    ...noteItems(card, 0, 0),
    { label: tr('Copy the file path'), run: () => copy(card.path, tr('Path copied')) },
  ], card.title)
}

const storage = [{
  label: 'Folder of the notes', note: 'The notes stay in the folder they are in.', button: 'Choose another folder',
  run: async () => {
    await pane.enqueue(pane.save)
    await chooseOther()
  },
}]

/** Pulling the notes down reads the folder again. */
function listenForPull() {
  const host = byId('notes')
  let from: number | null = null
  host.addEventListener('touchstart', (e) => { from = host.scrollTop <= 0 ? e.touches[0].clientY : null }, { passive: true })
  host.addEventListener('touchend', (e) => {
    if (from !== null && host.scrollTop <= 0 && e.changedTouches[0].clientY - from > PULL_PX) void refresh()
    from = null
  }, { passive: true })
}

function listen() {
  void onBackButtonPress(back).catch(() => {})
  // Without it the notes are read all the same.
  void api.watchReading(hearProgress).catch(() => {})
  for (const button of document.querySelectorAll<HTMLElement>('[data-back]')) button.onclick = back
  byId('open-drawer').onclick = () => openDrawer(storage)
  byId('new-note').onclick = () => quick.open({ title: '', text: '', folder: home.folder() })
  byId('note-menu').onclick = openNoteMenu
  byId('refresh').onclick = () => { void refresh() }
  listenForPull()
  let leftAt = 0
  document.addEventListener('visibilitychange', () => {
    if (!screen) return
    if (document.hidden) {
      leftAt = Date.now()
      quick.keepDraft()
      run(async () => { await pane.enqueue(pane.save); await api.rest() })
    } else if (Date.now() - leftAt >= REFRESH_AFTER_AWAY_MS) void refresh()
  })
}

/** Everything starts anew with the notes of another folder. */
async function chooseOther() {
  if (await chooseFolder()) location.reload()
}

async function start() {
  try { await enter() } catch (error) {
    showFailure(error, () => { void start() }, () => { chooseOther().catch(showError) })
  }
}

async function enter() {
  const now = await api.start()
  if (now.isLocked) await askPassword()
  if (!now.hasVault) await askForFolder(await api.isTrial())
  showWaiting()
  await state.reopen()
  await home.takeOldLooks()
  byId('gate').hidden = true
  byId('shell').hidden = false
  layout()
  home.draw()
  quick.openDraft()
  watchReminders()
  if (screen.isFromCopy) void refresh()
  else {
    readAt = new Date()
    drawBusy()
  }
}

state.setUp({ draw, showPane: showNotePage, open, shownPath })
views.setUp(layout)
quick.setUp(layout)
home.setUp()
pane.setUp(state.replaceCard, () => { if (screen) drawFoot() },
  { openNote: (title) => run(() => state.openByTitle(title)), openAttachment: () => toast(tr('Attachments cannot be opened on the phone yet.')) }, true)
pane.watchQueue((busy) => { isBusy = busy; drawBusy() })
setLanguage('system')
drawToolbar()
listen()
void start()
