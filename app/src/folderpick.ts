// Choosing a folder for a note on a phone, or making one for it.
import * as api from './api'
import { ask, openSheet } from './dialogs'
import { tr } from './i18n'
import { change, screen } from './state'

/** Gives the name of the new folder; null when none was made. */
export async function makeFolder(): Promise<string | null> {
  const answer = await ask(tr('New folder'), [{ label: tr('Folder name') }], tr('Create'))
  if (!answer?.[0].trim()) return null
  const before = new Set(screen.folders.map((f) => f.name))
  await change(() => api.createFolder(answer[0]))
  // Its name may have lost what a file name cannot have; or it was there before.
  const made = screen.folders.find((f) => !before.has(f.name)) ?? screen.folders.find((f) => f.name === answer[0].trim())
  return made?.name ?? null
}

/** '' is the root; null when the user went back. */
export async function pickFolder(heading: string, now: string): Promise<string | null> {
  let choice: string | null = null
  let isNew = false
  const to = (name: string, label: string) => ({ label, isOn: name === now, run: () => { choice = name } })
  await openSheet([to('', tr('Root folder')), ...screen.folders.map((f) => to(f.name, f.name)),
    { label: `+ ${tr('New folder')}`, run: () => { isNew = true } }], heading)
  return isNew ? makeFolder() : choice
}
