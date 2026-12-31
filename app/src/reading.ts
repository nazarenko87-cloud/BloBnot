import { openUrl } from '@tauri-apps/plugin-opener'
import MarkdownIt from 'markdown-it'
import { openMenuUnder, showError, toast } from './dialogs'
import { el, iconButton } from './dom'
import { tr } from './i18n'
import { decodeName, fieldLines, tsv } from './marks'
import { isSticker, pictureSource } from './pictures'

// HTML in a note is shown as text: a note never brings code into the window.
const md = new MarkdownIt({ html: false, linkify: true })
const escape = md.utils.escapeHtml

const WIKI = /\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]/y
const REMINDER = /\{\{remind:([^}]+)\}\}/y
const BOX = /^\[([ xX])\]\s/
const CALLOUT = /^\[!(NOTE|WARNING|IMPORTANT)\][ \t]*(?:\n|$)/i
const CALLOUT_TITLES: Record<string, string> = { note: 'Note', warning: 'Warning', important: 'Important' }

md.inline.ruler.before('link', 'note', (state, silent) => {
  WIKI.lastIndex = REMINDER.lastIndex = state.pos
  const link = WIKI.exec(state.src)
  const reminder = link ? null : REMINDER.exec(state.src)
  const found = link ?? reminder
  if (!found) return false
  if (!silent) {
    const token = state.push(link ? 'note_link' : 'reminder', '', 0)
    token.meta = { title: found[1].trim() }
    token.content = link ? found[2] ?? found[1] : found[1].replace(/[T ](\d\d:\d\d).*$/, ' $1')
  }
  state.pos += found[0].length
  return true
})
md.renderer.rules.note_link = (tokens, i) =>
  `<a href="#" data-note="${escape(tokens[i].meta?.title as string)}">${escape(tokens[i].content)}</a>`
md.renderer.rules.reminder = (tokens, i) => `<span class="reminder"><i class="i-bell"></i> ${escape(tokens[i].content)}</span>`
md.renderer.rules.image = (tokens, i) => {
  const target = String(tokens[i].attrGet('src'))
  const source = pictureSource(target)
  if (!source) return `<span class="picture"><i class="i-picture"></i> ${escape(tokens[i].content || target)}</span>`
  // The address stands first: the export looks for it there.
  return `<img src="${escape(source)}" alt="${escape(tokens[i].content)}"${isSticker(target) ? ' class="sticker"' : ''}>`
}

/** `> [!NOTE]` and its like get a title and a colour of their own. */
md.core.ruler.before('inline', 'callouts', (state) => {
  state.tokens.forEach((token, i) => {
    const text = token.type === 'blockquote_open' && state.tokens[i + 2]
    const found = text && text.type === 'inline' && CALLOUT.exec(text.content)
    if (!found) return
    text.content = text.content.slice(found[0].length)
    token.attrJoin('class', `callout ${found[1].toLowerCase()}`)
    token.meta = { callout: found[1].toLowerCase() }
  })
})
md.renderer.rules.blockquote_open = (tokens, i, options, _env, self) => {
  const kind = tokens[i].meta?.callout as string | undefined
  return self.renderToken(tokens, i, options) + (kind ? `<strong>${escape(tr(CALLOUT_TITLES[kind]))}</strong>\n` : '')
}

/** Turns `[ ] ` at the start of a list item into a box that knows its line. */
md.core.ruler.after('inline', 'boxes', (state) => {
  state.tokens.forEach((token, i) => {
    // A table tells its lines, to be copied as they are written.
    if (token.type === 'table_open') token.attrSet('data-lines', token.map!.join())
    const box = token.type === 'inline' && state.tokens[i - 2]?.type === 'list_item_open' && BOX.exec(token.content)
    const first = token.children?.[0]
    if (!box || !first || first.type !== 'text') return
    first.content = first.content.slice(box[0].length)
    const input = new state.Token('box', '', 0)
    input.meta = { line: token.map![0], isOn: box[1] !== ' ', text: token.content.slice(box[0].length) }
    token.children!.unshift(input)
    state.tokens[i - 2].attrJoin('class', 'task')
  })
})
md.renderer.rules.box = (tokens, i) =>
  `<input type="checkbox" aria-label="${escape(tokens[i].meta?.text as string)}" data-line="${tokens[i].meta?.line}"${tokens[i].meta?.isOn ? ' checked' : ''}> `

export interface Actions {
  openNote: (title: string) => void
  toggleBox: (line: number) => void
  openAttachment: (name: string) => void
}

const linesOf = (body: string) => {
  const lines = body.split(/\r?\n/)
  return { lines, skipped: fieldLines(lines) }
}

/** The note without its fields, as HTML that is safe to show. */
export function html(body: string): string {
  const { lines, skipped } = linesOf(body)
  return md.render(lines.slice(skipped).join('\n'))
}

export function render(host: HTMLElement, body: string, actions: Actions) {
  const { lines, skipped } = linesOf(body)
  host.innerHTML = html(body)
  addCopyButtons(host, lines.slice(skipped))
  host.onclick = (e) => {
    const target = e.target as HTMLElement
    if (target instanceof HTMLInputElement) return actions.toggleBox(Number(target.dataset.line) + skipped)
    const link = target.closest('a')
    if (!link) return
    // The window itself never goes anywhere.
    e.preventDefault()
    const address = link.getAttribute('href') ?? ''
    if (link.dataset.note) actions.openNote(link.dataset.note)
    else if (address.startsWith('attachments/')) actions.openAttachment(decodeName(address.slice('attachments/'.length)))
    else if (/^(https?|mailto):/i.test(link.href)) openUrl(link.href).catch(showError)
  }
  // The middle button would open a window of its own.
  host.onauxclick = (e) => { if ((e.target as HTMLElement).closest('a')) e.preventDefault() }
}

export const copy = (text: string, told: string) => {
  navigator.clipboard.writeText(text).then(() => toast(told), showError)
}

/** Code and tables get a button of their own to copy them. */
function addCopyButtons(host: HTMLElement, lines: string[]) {
  const wrap = (block: HTMLElement, button: HTMLElement) => {
    const box = el('div', { className: 'block' })
    block.replaceWith(box)
    box.append(block, button)
  }
  for (const block of host.querySelectorAll('pre')) {
    wrap(block, iconButton('copy', tr('Copy code'), () => copy(block.textContent.replace(/\n$/, ''), tr('Code copied'))))
  }
  for (const table of host.querySelectorAll('table')) {
    const button = iconButton('copy', tr('Copy table'), () => openMenuUnder(button, [
      { label: tr('Copy for Excel'), run: () => copy(
        tsv([...table.rows].map((row) => [...row.cells].map((cell) => cell.textContent))), tr('Table copied for Excel')) },
      { label: tr('Copy as Markdown'), run: () => copy(
        lines.slice(...table.dataset.lines!.split(',').map(Number)).join('\n').trim(), tr('Table copied as Markdown')) },
    ]))
    wrap(table, button)
  }
}

/** Marks the first place of `text` and scrolls to it. */
export function mark(host: HTMLElement, text: string) {
  const walker = document.createTreeWalker(host, NodeFilter.SHOW_TEXT)
  const wanted = text.toLowerCase()
  while (walker.nextNode()) {
    const node = walker.currentNode as Text
    const at = node.data.toLowerCase().indexOf(wanted)
    if (at < 0) continue
    const range = new Range()
    range.setStart(node, at)
    range.setEnd(node, Math.min(at + text.length, node.length))
    CSS.highlights.set('found', new Highlight(range))
    node.parentElement?.scrollIntoView({ block: 'center' })
    return
  }
}
