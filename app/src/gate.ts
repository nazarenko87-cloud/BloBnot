// What comes before the notes: the password, the folder they are in and the first backup.
import { open } from '@tauri-apps/plugin-dialog'
import * as api from './api'
import { byId, el } from './dom'
import { toast } from './dialogs'
import { errorText, tr } from './i18n'

export function gate(title: string, ...content: (Node | string)[]) {
  byId('shell').hidden = true
  byId('gate').hidden = false
  byId('gate').replaceChildren(el('div', {}, el('h1', {}, title), ...content))
}

/** The notes could not be opened: nothing is shown but the reason. */
export function showFailure(error: unknown, retry: () => void, chooseOther?: () => void) {
  gate(tr('Could not open the notes'), el('p', { className: 'error', role: 'alert' }, errorText(error)),
    el('div', { className: 'buttons' }, el('button', { className: 'accent', onclick: retry }, tr('Try again')),
      ...(chooseOther ? [el('button', { onclick: chooseOther }, tr('Choose another folder'))] : [])))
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

/** Lets the user choose the folder of the notes on a PC and goes on with it. */
export async function chooseFolder(): Promise<boolean> {
  const folder = await open({ directory: true, title: tr('Choose the folder') })
  if (folder !== null) await api.useFolder(folder)
  return folder !== null
}

/** A button for work that can fail; the reason stands in `error`. */
function working(label: string, progress: HTMLElement, error: HTMLElement, job: () => Promise<unknown>) {
  const button = el('button', {}, tr(label))
  button.onclick = async () => {
    const buttons = button.parentElement!
    error.textContent = ''
    buttons.inert = true
    progress.hidden = false
    try { await job() } catch (e) { error.textContent = errorText(e) }
    buttons.inert = false
    progress.hidden = true
  }
  return button
}

/** Resolves once `choose` took a folder. */
export function askForFolder(choose: () => Promise<boolean>, looking: string, ...hints: string[]): Promise<void> {
  return new Promise((done) => {
    const error = el('p', { className: 'error', role: 'alert' })
    const progress = el('p', { hidden: true, role: 'status' }, looking)
    const button = working('Choose the folder', progress, error, async () => { if (await choose()) done() })
    button.className = 'accent'
    gate(tr('Where are your notes?'), ...hints.map((hint) => el('p', {}, hint)), el('div', { className: 'buttons' }, button), progress, error)
  })
}

/** Before version 3 opens the notes in `folder` for the first time. Resolves
 *  once they are packed, or when the user goes on after that failed. */
export function backUpFirst(folder: string, chooseOther: () => Promise<unknown>): Promise<void> {
  return new Promise((done) => {
    const error = el('p', { className: 'error', role: 'alert' })
    const progress = el('p', { hidden: true, role: 'status' })
    const told = (percent: number) => { progress.textContent = tr('Backing up… {percent}%', { percent }) }
    const anyway = el('button', { hidden: true, onclick: () => done() }, tr('Open without a backup'))
    const make = working('Make a backup and open', progress, error, async () => {
      told(0)
      try {
        toast(tr('Backup saved: {path}', { path: await api.backUp(told) }))
        done()
      } catch (e) {
        anyway.hidden = false
        throw e
      }
    })
    make.className = 'accent'
    gate(tr('A backup comes first'),
      el('p', {}, tr('Version 3 opens this folder for the first time. All of it is packed into one .zip file in the downloads folder before that.')),
      el('p', { className: 'path' }, folder),
      el('div', { className: 'buttons' }, make, el('button', { onclick: () => { chooseOther().catch((e) => { error.textContent = errorText(e) }) } }, tr('Choose another folder')), anyway),
      progress, error)
  })
}

export const showWaiting = () => gate('BloBnot', el('p', { className: 'waiting', role: 'status' }, tr('Reading the notes…')))
