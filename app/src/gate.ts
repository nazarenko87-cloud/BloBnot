// What comes before the notes: the password and the first copy of the vault.
import { open } from '@tauri-apps/plugin-dialog'
import * as api from './api'
import { byId, el } from './dom'
import { ask, confirmed, toast } from './dialogs'
import { countNotes, errorText, tr } from './i18n'

function gate(title: string, ...content: (Node | string)[]) {
  byId('shell').hidden = true
  byId('gate').hidden = false
  byId('gate').replaceChildren(el('div', {}, el('h1', {}, title), ...content))
}

/** The notes could not be opened: nothing is shown but the reason. */
export function showFailure(error: unknown, retry: () => void) {
  gate(tr('Could not open the notes'), el('p', { className: 'error', role: 'alert' }, errorText(error)),
    el('button', { className: 'accent', onclick: retry }, tr('Try again')))
}

/** Resolves once the right password was given. */
export function askPassword(): Promise<void> {
  return new Promise((done) => {
    const input = el('input', { type: 'password', autofocus: true })
    const wrong = el('p', { className: 'error', role: 'alert' })
    const form = el('form', {}, el('label', {}, tr('Password'), input), wrong, el('button', { className: 'accent' }, tr('Unlock')))
    form.onsubmit = async (e) => {
      e.preventDefault()
      try {
        if (await api.unlock(input.value)) return done()
        wrong.textContent = tr('Wrong password')
      } catch (error) { wrong.textContent = errorText(error) }
      input.select()
    }
    gate(tr('BloBnot is locked'), form)
    input.focus()
  })
}

const pickFolder = () => open({ directory: true, title: tr('The folder of notes to copy') })

async function copyFrom(from: string) {
  const count = await api.copyVault(from)
  if (count !== null) toast(tr('Copied: {what}', { what: countNotes(count) }))
}

/** Resolves once there is a copy to open. */
export function askForCopy(suggested: string | null): Promise<void> {
  return new Promise((done) => {
    const error = el('p', { className: 'error', role: 'alert' })
    const make = async (from: string | null) => {
      if (!from) return
      error.textContent = ''
      buttons.inert = true
      progress.hidden = false
      try {
        await copyFrom(from)
        done()
      } catch (e) { error.textContent = errorText(e) }
      buttons.inert = false
      progress.hidden = true
    }
    const progress = el('p', { hidden: true, role: 'status' }, tr('Copying…'))
    const buttons = el('div', { className: 'buttons' },
      ...(suggested ? [el('button', { className: 'accent', onclick: () => make(suggested) }, tr('Copy these notes'))] : []),
      el('button', { onclick: () => { void pickFolder().then(make, (e) => { error.textContent = errorText(e) }) } }, tr('Choose another folder')))
    gate(tr('A copy of the notes is needed'),
      el('p', {}, tr('This is a trial version and works only with a copy. Your notes stay as they are: they are only read.')),
      ...(suggested ? [el('p', { className: 'path' }, suggested)] : []), buttons, progress, error)
  })
}

export async function changePassword() {
  const { hasPassword } = await api.start()
  const now = hasPassword ? [{ label: tr('Current password'), type: 'password' as const }] : []
  const answer = await ask(tr(hasPassword ? 'Change password' : 'Set password'),
    [...now, { label: hasPassword ? tr('New password (empty = remove)') : tr('New password'), type: 'password' },
      { label: tr('New password again'), type: 'password' }],
    tr('Save'), tr('The password locks the window. It does not encrypt the files of the notes.'))
  if (!answer) return
  const again = answer.pop()!
  const next = answer.pop()!
  if (next !== again) return toast(tr('The new passwords differ, nothing was changed'))
  if (!next && !hasPassword) return
  if (!(await api.setPassword(answer[0] ?? '', next))) return toast(tr('Wrong current password'))
  toast(tr(next ? 'Password set — app will lock on next launch' : 'Password removed'))
}

/** Takes a new copy after a yes; `replace` does it between saving and showing. */
export async function copyAgain(replace: (copy: () => Promise<void>) => Promise<void>) {
  const from = (await api.start()).suggested ?? await pickFolder()
  const isSure = from && await confirmed(tr('Take a new copy?'),
    tr('It is taken anew from "{from}". All you wrote in this trial version goes to the folder vault-copy-previous and is gone when the next copy is taken.', { from }),
    tr('Take a copy'))
  if (from && isSure) await replace(() => copyFrom(from))
}

/** Brings the attachments a copy was made without, once the user agrees. */
export async function bringAttachments() {
  const from = (await api.start()).suggested ?? await pickFolder()
  if (!from) return
  const count = await api.copyAttachments(from)
  toast(tr('Attachments copied: {count}', { count }))
}
