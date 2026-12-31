// What can be done with a note.
import * as api from './api'
import { type Item, ask, openMenu, toast } from './dialogs'
import { isPhone } from './dom'
import { copyContext, exportHtml, exportPdf } from './exports'
import { pickFolder } from './folderpick'
import { reminderOf } from './foot'
import { tr } from './i18n'
import * as pane from './pane'
import { setReminder } from './reminders'
import { change, relocate, run, screen } from './state'

export const rename = (path: string, title: string) => relocate(() => api.renameNote(path, title))

function openMove(card: api.Card, x: number, y: number) {
  const to = (name: string, label: string): Item =>
    ({ label, isOn: card.folder === name, run: () => run(() => relocate(() => api.moveNote(card.path, name))) })
  openMenu(x, y, [to('', tr('Root folder')), ...screen.folders.map((f) => to(f.name, f.name))])
}

async function moveOnPhone(card: api.Card) {
  const to = await pickFolder(tr('Move to folder…'), card.folder)
  if (to !== null && to !== card.folder) await relocate(() => api.moveNote(card.path, to))
}

async function remove(card: api.Card) {
  let shelved = ''
  await change(async () => {
    const [title, next] = await api.deleteNote(card.path)
    shelved = title
    return next
  })
  toast(tr('"{title}" is in the trash', { title: card.title }), {
    label: tr('Undo'), run: () => run(() => change(() => api.undoDelete(shelved))),
  })
}

async function askGlyph(card: api.Card) {
  const answer = await ask(tr('Glyph for "{title}"', { title: card.title }),
    [{ label: tr('Paste an emoji, e.g. 🚀'), value: card.glyph ?? '' }], tr('Save'))
  if (answer) await change(() => api.setGlyph(card.title, answer[0].trim() || null))
}

export function noteItems(card: api.Card, x: number, y: number): Item[] {
  const item = (label: string, job: () => Promise<unknown>) => ({ label: tr(label), run: () => run(job) })
  // A secret text goes out only while it is on the screen.
  const isOpen = card.path === pane.currentPath() && pane.isShown()
  return [
    item(card.isPinned ? 'Unpin' : 'Pin', () => change(() => api.togglePin(card.title))),
    item('Rename…', async () => {
      const answer = await ask(tr('Rename note'), [{ label: tr('Note title'), value: card.title }], tr('Rename'))
      if (answer) await rename(card.path, answer[0])
    }),
    { label: tr('Move to folder…'), run: () => (isPhone() ? run(() => moveOnPhone(card)) : openMove(card, x, y)) },
    item('Set a reminder…', () => setReminder(card.title, reminderOf(card.title))),
    item('Set glyph…', () => askGlyph(card)),
    item(card.isSecret ? 'Unmark secret' : 'Mark as secret', () => change(() => api.toggleSecret(card.title))),
    ...(isOpen ? [
      item('Export PDF', () => exportPdf(card)),
      item('Export HTML', () => exportHtml(card)),
      item('Copy AI context', () => copyContext(card)),
    ] : []),
    item('Move to the archive', async () => {
      await change(() => api.archiveNote(card.path))
      toast(tr('"{title}" is in the archive', { title: card.title }))
    }),
    item('Move to the trash', () => remove(card)),
  ]
}
