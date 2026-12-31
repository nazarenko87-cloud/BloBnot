// What stands above the open note: the tabs, its name and its buttons.
import * as api from './api'
import { openMenuUnder, showError, toast } from './dialogs'
import { byId, el, iconButton } from './dom'
import { reminderOf } from './foot'
import { dayAndTime, tr } from './i18n'
import { noteItems, rename } from './notemenu'
import * as pane from './pane'
import { removeReminder, setReminder } from './reminders'
import { change, close, current, run, screen, select } from './state'
import { remindOfLine } from './toolbar'

function drawTabs() {
  const host = byId('tabs')
  const titles = new Map(screen.notes.map((card) => [card.path, card.title]))
  const { open, current: shown } = screen.tabs
  host.hidden = open.length < 2
  host.replaceChildren(...open.map((path) => {
    const title = titles.get(path) ?? path
    const tab = el('button', { role: 'tab', textContent: title, title, onclick: () => select(path) })
    tab.setAttribute('aria-selected', String(path === shown))
    const cross = iconButton('close', `${tr('Close tab')} (Ctrl+W)`, () => close(path))
    cross.tabIndex = -1
    const box = el('span', { className: 'tab', onauxclick: (e) => { if (e.button === 1) close(path) } }, tab, cross)
    // Else the middle button starts scrolling the page.
    box.onmousedown = (e) => { if (e.button === 1) e.preventDefault() }
    return box
  }))
  host.querySelector('[aria-selected=true]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}

/** A button with a sign, and whether what it stands for is on. */
function setSign(id: string, sign: string, title: string, isOn: boolean) {
  const button = byId(id)
  button.className = `icon ${sign}`
  button.classList.toggle('on', isOn)
  button.title = button.ariaLabel = title
}

export function drawHead() {
  drawTabs()
  const card = current()
  const title = byId<HTMLInputElement>('title')
  if (document.activeElement !== title) title.value = card?.title ?? ''
  byId('folder').textContent = card?.folder ? `${card.folder}  ›` : ''
  const isPinned = card?.isPinned ?? false
  if (isPinned) setSign('pin', 'i-pin', tr('Unpin'), true)
  else setSign('pin', 'i-unpinned', tr('Pin'), false)
  const when = card ? reminderOf(card.title) : null
  if (when === null) setSign('remind', 'i-bell', tr('Reminders'), false)
  else setSign('remind', 'i-ringing', `${tr('Reminders')}: ${dayAndTime(new Date(when))}`, true)
  drawFocus()
}

/** Only the note is on the screen, without the menu and the list. */
export const isFocused = () => document.body.classList.contains('focused')
export function setFocused(isOn: boolean) {
  document.body.classList.toggle('focused', isOn)
  drawFocus()
}
const drawFocus = () => (isFocused() ? setSign('focus', 'i-shrink', tr('Leave focus mode (Esc)'), true)
  : setSign('focus', 'i-expand', tr('Focus mode (Ctrl+.)'), false))

function openReminders() {
  const card = current()
  if (!card) return
  const when = reminderOf(card.title)
  openMenuUnder(byId('remind'), [
    { label: tr(when === null ? 'Reminder on note' : 'Change the reminder'), run: () => run(() => setReminder(card.title, when)) },
    ...(when === null ? [] : [{ label: tr('Remove the reminder'), run: () => removeReminder(card.title) }]),
    ...(pane.isShown() ? [{ label: tr('Reminder on line (at cursor)'), run: () => run(remindOfLine) }] : []),
  ])
}

async function copyPath(vault: string) {
  const card = current()
  if (!card) return
  // As the system writes it.
  const way = vault.includes('\\') ? '\\' : '/'
  await navigator.clipboard.writeText([vault, ...card.path.split('/')].join(way))
  toast(tr('Path copied'))
}

/** `vault` gives the folder of the notes. */
export function listen(vault: () => string) {
  byId('note-menu').onclick = () => {
    const card = current()
    const place = byId('note-menu').getBoundingClientRect()
    if (card) openMenuUnder(byId('note-menu'), noteItems(card, place.left, place.bottom))
  }
  byId('pin').onclick = () => { const card = current(); if (card) run(() => change(() => api.togglePin(card.title))) }
  byId('focus').onclick = () => setFocused(!isFocused())
  byId('remind').onclick = openReminders
  byId('copy-path').onclick = () => { copyPath(vault()).catch(showError) }
  for (const button of byId('mode').querySelectorAll('button')) button.onclick = () => pane.setMode(button.dataset.mode as pane.Mode)
  const title = byId<HTMLInputElement>('title')
  title.onkeydown = (e) => {
    if (e.key === 'Escape') title.value = current()?.title ?? ''
    if (e.key === 'Escape' || e.key === 'Enter') { title.blur(); pane.focus() }
  }
  title.onchange = () => {
    const path = pane.currentPath()
    if (path) run(() => rename(path, title.value).finally(drawHead))
  }
}
