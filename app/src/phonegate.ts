// What comes before the notes on a phone: the folder they are in.
import * as api from './api'
import { confirmed } from './dialogs'
import { askForFolder as ask } from './gate'
import { countNotes, tr } from './i18n'

/** Lets the user pick a folder and goes on with it. The trial version writes
 *  into the folder, so it asks once more when there are notes in it. */
export async function chooseFolder(): Promise<boolean> {
  const offer = await api.pickFolder()
  if (!offer) return false
  const isSure = !offer.notes || !(await api.isTrial()) || await confirmed(tr('Is this a copy of your notes?'),
    tr('Folder "{name}". {notes}. This trial version writes into it. Choose the folder of a copy, not the one you work with.',
      { name: offer.name ?? '', notes: countNotes(offer.notes) }), tr('Yes, it is a copy'))
  if (isSure) await api.useFolder(offer.id)
  return isSure
}

/** Resolves once there is a folder to open. */
export const askForFolder = (isTrial: boolean) => ask(chooseFolder, tr('Looking into the folder…'),
  tr('Choose the folder of your notes, for example on Google Drive.'),
  ...(isTrial ? [tr('This is a trial version. First copy the folder of your notes and choose that copy here.')] : []))
