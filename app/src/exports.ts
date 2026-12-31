// The open note as a file for others, and the whole vault as an archive.
import * as api from './api'
import { openStatus, toast } from './dialogs'
import { byId, el, isPhone, isWindows } from './dom'
import { errorText, tr } from './i18n'
import * as pane from './pane'
import { copy, html } from './reading'

/** The note with its name and fields, as it goes on paper. */
function sheet(card: api.Card): string {
  const fields = Object.entries(card.fields).flatMap(([key, value]) => [el('dt', {}, key), el('dd', {}, value)])
  const body = html(pane.text())
  const hasTitle = new RegExp(`^<h1>${RegExp.escape(el('p', {}, card.title).innerHTML)}</h1>`).test(body)
  const top = el('div', {}, ...(hasTitle ? [] : [el('h1', {}, card.title)]), ...(fields.length ? [el('dl', {}, ...fields)] : []))
  // A page of its own has no signs of the program.
  const plain = body.replaceAll('<i class="i-bell"></i>', '⏰').replaceAll('<i class="i-picture"></i>', '🖼')
  return top.innerHTML + plain.replaceAll('<input type="checkbox"', '<input type="checkbox" disabled')
}

/** `job` gives where the file is, or null when there is nothing to tell. */
export async function finish(job: () => Promise<string | null>) {
  try {
    const path = await job()
    if (path !== null) toast(tr('Saved: {path}', { path }))
  } catch (error) { toast(tr('Export failed: {error}', { error: errorText(error) })) }
}

export const exportHtml = (card: api.Card) =>
  finish(async () => {
    if (!isPhone()) return pane.enqueue(() => api.exportHtml(card.path, sheet(card)))
    return await api.savePage(card.path, sheet(card)) ? `${card.title}.html` : null
  })

export const exportPdf = (card: api.Card) => finish(() => pane.enqueue(async () => {
  const paper = byId('print')
  paper.innerHTML = sheet(card)
  try {
    // A picture that is not there leaves an empty place, not a failure.
    await Promise.allSettled([...paper.querySelectorAll('img')].map((picture) => picture.decode()))
    if (isPhone()) await api.print(card.title)
    else if (isWindows) return await api.exportPdf(card.path)
    // The system's own window has a printer that writes PDF files.
    else print()
    return null
  } finally {
    // Elsewhere it is drawn while the system's window is open: it goes with the next one.
    if (isWindows && !isPhone()) paper.replaceChildren()
  }
}))

export const copyContext = async (card: api.Card) =>
  copy(await api.noteContext(card.path), tr('AI context copied to clipboard'))

let isRunning = false
export const isBackingUp = () => isRunning

/** Packs the vault while the window goes on; a message tells how far it is. */
export async function backUp() {
  if (isRunning) return
  isRunning = true
  const told = (percent: number) => tr('Backing up… {percent}%', { percent })
  const status = openStatus(told(0))
  try {
    await pane.enqueue(pane.save)
    toast(tr('Backup saved: {path}', { path: await api.backUp((percent) => status.tell(told(percent))) }))
  } catch (error) {
    toast(tr('Backup failed: {error}', { error: errorText(error) }))
  } finally {
    isRunning = false
    status.close()
  }
}
