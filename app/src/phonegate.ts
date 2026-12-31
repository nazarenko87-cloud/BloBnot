// What comes before the notes on a phone: the folder they are in.
import * as api from './api'
import { confirmed } from './dialogs'
import { el } from './dom'
import { gate } from './gate'
import { countNotes, errorText, tr } from './i18n'

/** Lets the user pick a folder and goes on with it. The trial version writes
 *  into the folder, so it asks once more when there are notes in it. */
export async function chooseFolder(): Promise<boolean> {
  const offer = await api.pickFolder()
  if (!offer) return false
  const isSure = !offer.notes || !(await api.isTrial()) || await confirmed(tr('Is this a copy of your notes?'),
    tr('Folder "{name}". {notes}. This trial version writes into it. Choose the folder of a copy, not the one you work with.',
      { name: offer.name ?? '', notes: countNotes(offer.notes) }), tr('Yes, it is a copy'))
  return isSure && await api.useFolder(offer.id)
}

/** Resolves once there is a folder to open. */
export function askForFolder(isTrial: boolean): Promise<void> {
  return new Promise((done) => {
    const error = el('p', { className: 'error', role: 'alert' })
    const progress = el('p', { hidden: true, role: 'status' }, tr('Looking into the folder…'))
    const button = el('button', { className: 'accent' }, tr('Choose the folder'))
    button.onclick = async () => {
      error.textContent = ''
      button.disabled = true
      progress.hidden = false
      try {
        if (await chooseFolder()) return done()
      } catch (e) { error.textContent = errorText(e) }
      button.disabled = false
      progress.hidden = true
    }
    gate(tr('Where are your notes?'),
      el('p', {}, tr('Choose the folder of your notes, for example on Google Drive.')),
      ...(isTrial ? [el('p', {}, tr('This is a trial version. First copy the folder of your notes and choose that copy here.'))] : []),
      button, progress, error)
  })
}

export const showWaiting = () => gate('BloBnot', el('p', { className: 'waiting', role: 'status' }, tr('Reading the notes…')))
