// Reminders: setting them, and telling when the time has come.
import { getCurrentWindow, UserAttentionType } from '@tauri-apps/api/window'
import * as api from './api'
import { ask, openDialog, showError } from './dialogs'
import { el, sign } from './dom'
import { tr } from './i18n'
import { localIso } from './marks'
import * as pane from './pane'
import { change, openByTitle, openNote, run } from './state'

const CHECK_MS = 20_000
const MINUTE = 60_000

/** Asks for a day and a time; an hour from now is offered. */
export async function askWhen(title: string, offered = new Date(Date.now() + 60 * MINUTE)): Promise<Date | null> {
  const answer = await ask(title, [{ label: tr('Day and time'), type: 'datetime-local', value: localIso(offered).slice(0, 16) }], tr('Save'))
  return answer && new Date(answer[0])
}

export async function setReminder(title: string, existing: number | null) {
  const when = await askWhen(tr('Reminder on note'), existing === null ? undefined : new Date(existing))
  if (when) await change(() => api.setReminder(title, localIso(when)))
}

function tomorrowMorning(): Date {
  const now = new Date()
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 9)
}

/** Tells of a reminder that is due. Left unanswered, it is told again. */
async function tell(due: api.Due) {
  let answer: (() => Promise<unknown>) | null = null
  const button = (label: string, job: () => Promise<unknown>, className = '') =>
    el('button', { className, onclick: () => { answer = job; dialog.close() } }, label)
  const later = (label: string, until: () => Date) =>
    button(label, () => change(() => api.settle(due, localIso(until()))))
  const open = async () => {
    if (due.kind === 'line') await openNote(due.path)
    await change(() => api.settle(due, null))
    if (due.kind === 'note') await openByTitle(due.title)
  }
  const { dialog, closed } = openDialog('ask due', tr('Reminder is due.'),
    el('h2', {}, sign('bell'), ` ${due.title}`), el('p', {}, tr('Remind me again in:')),
    el('div', { className: 'buttons' },
      later(tr('10 minutes'), () => new Date(Date.now() + 10 * MINUTE)),
      later(tr('1 hour'), () => new Date(Date.now() + 60 * MINUTE)),
      later(tr('Tomorrow at 9:00'), tomorrowMorning)),
    el('footer', {}, ...(due.kind === 'event' ? [] : [button(tr('Open note'), open)]),
      button('OK', () => change(() => api.settle(due, null)), 'accent')))
  // A click beside it must not be taken for an answer.
  dialog.onpointerdown = null
  await closed
  await (answer as (() => Promise<unknown>) | null)?.()
}

/** Looks for due reminders from now on. One is told at a time. */
export function watchReminders() {
  const check = async () => {
    if (document.querySelector('dialog')) return
    const due = await pane.enqueue(api.due)
    if (!due || document.querySelector('dialog')) return
    if (!document.hasFocus()) void getCurrentWindow().requestUserAttention(UserAttentionType.Critical).catch(() => {})
    await tell(due)
  }
  let isBusy = false
  const look = () => {
    if (isBusy) return
    isBusy = true
    check().catch(showError).finally(() => { isBusy = false })
  }
  look()
  setInterval(look, CHECK_MS)
}

export const removeReminder = (title: string) => run(() => change(() => api.setReminder(title, null)))
