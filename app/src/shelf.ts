// The archive and the trash.
import * as api from './api'
import { confirmed, openDialog, showError } from './dialogs'
import { el } from './dom'
import { stamp, tr } from './i18n'
import * as pane from './pane'
import { change } from './state'

export async function openShelf(shelf: api.Shelf) {
  const isTrash = shelf === 'trash'
  const title = tr(isTrash ? 'Trash' : 'Archive')
  const list = el('ul', { className: 'rows' })
  const close = el('button', { onclick: () => dialog.close() }, tr('Close'))
  const empty = el('button', { hidden: true }, tr('Empty the trash'))
  const { dialog, closed } = openDialog('shelf', title, el('h2', {}, title), list, el('footer', {}, empty, close))

  const erase = async (notes: api.Shelved[], question: string) => {
    if (!(await confirmed(question, tr('This cannot be undone.'), tr('Delete forever')))) return
    await pane.enqueue(() => api.deleteForever(shelf, notes.map((note) => note.path)))
    await load()
  }
  const row = (note: api.Shelved) => el('li', {},
    el('span', {}, note.title), el('small', {}, stamp(note.modified)),
    el('button', { onclick: () => {
      change(() => api.restoreNote(shelf, note.path)).then(load).catch(showError)
    } }, tr('Put back')),
    el('button', { onclick: () => {
      erase([note], tr('Delete "{title}" forever?', { title: note.title })).catch(showError)
    } }, tr('Delete')))
  const load = async () => {
    const notes = await pane.enqueue(() => api.loadShelf(shelf))
    list.replaceChildren(...(notes.length ? notes.map(row)
      : [el('li', { className: 'empty' }, tr(isTrash ? 'The trash is empty.' : 'The archive is empty.'))]))
    empty.hidden = !isTrash || !notes.length
    empty.onclick = () => {
      erase(notes, tr('Delete all {n} notes in the trash forever?', { n: notes.length })).catch(showError)
    }
  }
  load().catch(showError)
  await closed
}
