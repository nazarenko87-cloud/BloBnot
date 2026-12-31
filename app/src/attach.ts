// Files attached to the open note.
import { getCurrentWebview } from '@tauri-apps/api/webview'
import { open, save } from '@tauri-apps/plugin-dialog'
import * as api from './api'
import { confirmed, openMenuUnder, showError, toast } from './dialogs'
import { byId, el, sign } from './dom'
import { errorText, tr } from './i18n'
import { attachmentLink, attachmentsIn, withoutAttachment } from './marks'
import * as pane from './pane'
import { run } from './state'

const UNITS = ['B', 'KB', 'MB', 'GB']
export function sizeText(bytes: number): string {
  const step = Math.min(Math.floor(Math.log2(Math.max(bytes, 1)) / 10), UNITS.length - 1)
  const size = bytes / 1024 ** step
  return `${size.toFixed(step && size < 10 ? 1 : 0)} ${UNITS[step]}`
}

/** Takes files in and names them in the note that was open when they came. */
function take(job: () => Promise<{ names: string[]; error: api.Problem | null }>) {
  if (!pane.isShown()) return Promise.resolve(toast(tr('Open a note first')))
  // Held, so no other note can be opened before the links are written.
  return pane.enqueue(() => pane.hold(async () => {
    const { names, error } = await job()
    if (names.length) pane.insert(`${names.map(attachmentLink).join('\n')}\n`)
    await pane.save()
    if (error) toast(tr('Could not attach the file: {error}', { error: errorText(error) }))
  }))
}

export async function attach() {
  const paths = await open({ multiple: true, title: tr('Attach file') })
  if (paths?.length) await take(() => api.attachFiles(paths))
}

/** Text is pasted as text: a copied table brings a picture of itself along. */
function onPaste(e: ClipboardEvent) {
  const data = e.clipboardData
  const picture = [...data?.files ?? []].find((file) => /^image\/(png|jpeg|gif|webp)$/.test(file.type))
  if (!picture || data?.getData('text/plain').trim()) return
  e.preventDefault()
  e.stopPropagation()
  run(() => take(async () => {
    const bytes = new Uint8Array(await picture.arrayBuffer())
    return { names: [await api.attachPicture(bytes, picture.type)], error: null }
  }))
}

export function listenForFiles() {
  byId('writing').addEventListener('paste', onPaste, { capture: true })
  const drop = byId('drop')
  getCurrentWebview().onDragDropEvent(({ payload }) => {
    const canTake = pane.isShown() && !byId('pane').hidden && !document.querySelector('dialog')
    drop.hidden = !canTake || payload.type === 'leave' || payload.type === 'drop'
    if (payload.type === 'drop' && canTake && payload.paths.length) run(() => take(() => api.attachFiles(payload.paths)))
  }).catch(showError)
}

async function saveAs(name: string) {
  const to = await save({ defaultPath: name })
  if (!to) return
  await api.saveAttachment(name, to)
  toast(tr('Saved: {path}', { path: to }))
}

async function remove(name: string) {
  const isSure = await confirmed(tr('Delete "{name}"?', { name }),
    tr('Its link is removed from the note. The file is deleted too, unless another note needs it.'), tr('Delete'))
  if (!isSure) return
  await pane.enqueue(() => pane.hold(async () => {
    pane.edit(withoutAttachment(pane.text(), name))
    await pane.save()
    // The file goes only once no text on the disk names it.
    if (!pane.isSafe()) return
    if (!(await api.deleteAttachment(name))) toast(tr('The file stays: another note needs it'))
  }))
}

export const openAttachment = (name: string) => run(() => api.openAttachment(name))

/** The files of the open note as a row of buttons; gives their number. */
export function drawFiles(host: HTMLElement): number {
  const names = attachmentsIn(pane.text())
  const buttons = names.map((name) => {
    const size = el('small')
    const button = el('button', { title: tr('Attachment menu'), onclick: () => openMenuUnder(button, [
      { label: tr('Open'), run: () => openAttachment(name) },
      { label: tr('Download'), run: () => run(() => saveAs(name)) },
      { label: tr('Delete'), run: () => run(() => remove(name)) },
    ]) }, sign('clip'), el('span', {}, name), size)
    return { button, size }
  })
  host.append(...buttons.map(({ button }) => button))
  if (names.length) api.attachmentSizes(names).then((sizes) => sizes.forEach((bytes, i) => {
    buttons[i].size.textContent = bytes === null ? tr('the file is missing') : sizeText(bytes)
  }), showError)
  return names.length
}
