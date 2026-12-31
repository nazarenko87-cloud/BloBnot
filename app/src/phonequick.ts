// A note written in one go on the phone. Its file is made when the page is left.
import * as api from './api'
import { confirmed } from './dialogs'
import { byId, el, iconButton } from './dom'
import { pickFolder } from './folderpick'
import { errorText, tr } from './i18n'
import { change, run } from './state'

/** The words of a page that Android closed before they were saved. */
const DRAFT = 'quick_draft'
interface Draft { title: string; text: string; folder: string }

let now: (() => Draft) | null = null
let onChange = () => {}
export const setUp = (changed: typeof onChange) => { onChange = changed }
export const isOpen = () => now !== null

/** Keeps the words while the program is out of sight. */
export function keepDraft() {
  const draft = now?.()
  if (draft?.title.trim() || draft?.text.trim()) localStorage.setItem(DRAFT, JSON.stringify(draft))
}

function close() {
  now = null
  localStorage.removeItem(DRAFT)
  byId('quick').replaceChildren()
  onChange()
}

/** Makes the note and leaves the page; nothing is made of an empty one. */
export async function finish() {
  const draft = now?.()
  const page = byId('quick')
  if (!draft || page.inert) return
  if (!draft.title.trim() && !draft.text.trim()) return close()
  page.inert = true
  try {
    await change(() => api.quickNote(draft.title, draft.text, draft.folder))
    close()
  } catch (error) {
    const isDropped = await confirmed(tr('Save failed'),
      tr('Could not create the note: {error}', { error: errorText(error) }), tr('Discard note'), tr('Keep editing'))
    if (isDropped) close()
  } finally { page.inert = false }
}

export function open(draft: Draft) {
  let { folder } = draft
  const title = el('input', { type: 'text', value: draft.title, placeholder: tr('Title'), ariaLabel: tr('Title') })
  const text = el('textarea', { value: draft.text, placeholder: tr('Text of the note'), ariaLabel: tr('Text of the note') })
  const place = el('button', { className: 'chip', onclick: () => run(async () => {
    folder = await pickFolder(tr('Folder for the note'), folder) ?? folder
    name()
  }) })
  const name = () => { place.textContent = `${tr('Folder')}: ${folder || tr('Root folder')}` }
  name()
  const leave = () => run(finish)
  byId('quick').replaceChildren(
    el('header', {}, iconButton('', tr('Back'), leave, 'icon i-back'), el('h1', {}, tr('New note')),
      iconButton('', tr('Save'), leave, 'icon i-check')), place, title, text)
  now = () => ({ title: title.value, text: text.value, folder })
  onChange()
  text.focus()
}

/** Goes on with the words that were left, if there are any. */
export function openDraft() {
  const saved = localStorage.getItem(DRAFT)
  if (saved) open(JSON.parse(saved))
}
