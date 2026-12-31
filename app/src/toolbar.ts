// The buttons over the text that is being written.
import type { EditorView } from '@codemirror/view'
import { attach } from './attach'
import { byId, el, iconButton, isPhone } from './dom'
import { startLines, toggleMark } from './editor'
import { tr } from './i18n'
import { newField, reminderMark } from './marks'
import * as pane from './pane'
import { askWhen } from './reminders'
import { chooseNote } from './search'
import { run } from './state'

const STICKERS = ['done', 'important', 'question', 'idea', 'warning', 'error', 'like', 'heart', 'loading', 'sync']

function openStickers(button: HTMLElement) {
  const box = el('div', { className: 'menu stickers', popover: 'auto' }, ...STICKERS.map((name) => {
    const target = `assets/stickers/${name}.png`
    return el('button', { onclick: () => { box.hidePopover(); pane.insert(`![sticker](${target})`) } },
      el('img', { src: `/${target}`, alt: name }))
  }))
  box.ontoggle = (e) => { if ((e as ToggleEvent).newState === 'closed') box.remove() }
  document.body.append(box)
  box.showPopover()
  const place = button.getBoundingClientRect()
  box.style.left = `${Math.min(place.left, innerWidth - box.offsetWidth - 8)}px`
  box.style.top = `${place.bottom + 4}px`
}

/** Makes a link of the chosen words, or of a note picked by its name. */
export async function linkNote() {
  let isSelected = false
  pane.withEditor((view) => {
    const { from, to } = view.state.selection.main
    isSelected = from !== to
    if (isSelected) view.dispatch({ changes: [{ from, insert: '[[' }, { from: to, insert: ']]' }], userEvent: 'input' })
  })
  const choice = isSelected ? null : await chooseNote()
  if (choice) pane.insert(`[[${choice.title}]]`)
}

async function finishLink() {
  const choice = await chooseNote()
  if (choice) pane.closeLink(choice.title)
}
pane.watchLinks(() => run(finishLink))

export async function remindOfLine() {
  const when = await askWhen(tr('Reminder on line (at cursor)'))
  if (when) pane.withEditor((view) => {
    const { to } = view.state.doc.lineAt(view.state.selection.main.head)
    view.dispatch({ changes: { from: to, insert: ` ${reminderMark(when)}` }, userEvent: 'input' })
  })
}

function addField() {
  const { caret, ...change } = newField(pane.text())
  pane.withEditor(() => pane.edit([change], caret))
}

export function drawToolbar() {
  const edit = (name: string, tip: string, job: (view: EditorView) => void) =>
    iconButton(name, tr(tip), () => pane.withEditor(job))
  const line = (name: string, tip: string, start: string) => edit(name, tip, (view) => startLines(view, start))
  const stickers = iconButton('smile', tr('Sticker'), () => openStickers(stickers))
  byId('tools').replaceChildren(
    edit('bold', 'Bold', toggleMark('**')), edit('italic', 'Italic', toggleMark('*')), line('heading', 'Heading', '# '), el('i'),
    line('list', 'Bullet list', '- '), line('numbers', 'Numbered list', '1. '), line('checklist', 'Checklist', '- [ ] '), el('i'),
    iconButton('link', tr('Link to note (Ctrl+K)'), () => run(linkNote)),
    ...(isPhone() ? [] : [iconButton('clip', tr('Attach file'), () => run(attach))]), stickers,
    iconButton('bell', tr('Reminder on line (at cursor)'), () => run(remindOfLine)),
    iconButton('field', tr('Add a field (shows in Table)'), addField),
  )
}
