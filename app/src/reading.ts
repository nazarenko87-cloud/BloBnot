import { openUrl } from '@tauri-apps/plugin-opener'
import MarkdownIt from 'markdown-it'
import { showError } from './dialogs'

// HTML in a note is shown as text: a note never brings code into the window.
const md = new MarkdownIt({ html: false, linkify: true })

const WIKI = /\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]/y
const REMINDER = /\{\{remind:([^}]+)\}\}/y
const BOX = /^\[([ xX])\]\s/

md.inline.ruler.before('link', 'note', (state, silent) => {
  WIKI.lastIndex = REMINDER.lastIndex = state.pos
  const link = WIKI.exec(state.src)
  const reminder = link ? null : REMINDER.exec(state.src)
  const found = link ?? reminder
  if (!found) return false
  if (!silent) {
    const token = state.push(link ? 'note_link' : 'reminder', '', 0)
    token.meta = { title: found[1].trim() }
    token.content = link ? found[2] ?? found[1] : found[1].replace('T', ' ')
  }
  state.pos += found[0].length
  return true
})
md.renderer.rules.note_link = (tokens, i) =>
  `<a href="#" data-note="${md.utils.escapeHtml(tokens[i].meta?.title as string)}">${md.utils.escapeHtml(tokens[i].content)}</a>`
md.renderer.rules.reminder = (tokens, i) => `<span class="reminder">⏰ ${md.utils.escapeHtml(tokens[i].content)}</span>`
// Pictures come with the attachments.
md.renderer.rules.image = (tokens, i) =>
  `<span class="picture">🖼 ${md.utils.escapeHtml(tokens[i].content || String(tokens[i].attrGet('src')))}</span>`

/** Turns `[ ] ` at the start of a list item into a box that knows its line. */
md.core.ruler.after('inline', 'boxes', (state) => {
  state.tokens.forEach((token, i) => {
    const box = token.type === 'inline' && state.tokens[i - 2]?.type === 'list_item_open' && BOX.exec(token.content)
    const first = token.children?.[0]
    if (!box || !first || first.type !== 'text') return
    first.content = first.content.slice(box[0].length)
    const input = new state.Token('box', '', 0)
    input.meta = { line: token.map![0], isOn: box[1] !== ' ' }
    token.children!.unshift(input)
    state.tokens[i - 2].attrJoin('class', 'task')
  })
})
md.renderer.rules.box = (tokens, i) =>
  `<input type="checkbox" data-line="${tokens[i].meta?.line}"${tokens[i].meta?.isOn ? ' checked' : ''}> `

/** Lines taken by the fields at the top of a note. */
export function fieldLines(lines: string[]): number {
  if (lines[0]?.trimEnd() !== '---') return 0
  return lines.findIndex((line, i) => i > 0 && line.trimEnd() === '---') + 1
}

export interface Actions { openNote: (title: string) => void; toggleBox: (line: number) => void }

export function render(host: HTMLElement, body: string, actions: Actions) {
  const lines = body.split(/\r?\n/)
  const skipped = fieldLines(lines)
  host.innerHTML = md.render(lines.slice(skipped).join('\n'))
  host.onclick = (e) => {
    const target = e.target as HTMLElement
    if (target instanceof HTMLInputElement) return actions.toggleBox(Number(target.dataset.line) + skipped)
    const link = target.closest('a')
    if (!link) return
    // The window itself never goes anywhere.
    e.preventDefault()
    if (link.dataset.note) actions.openNote(link.dataset.note)
    else if (/^(https?|mailto):/i.test(link.href)) openUrl(link.href).catch(showError)
  }
  // The middle button would open a window of its own.
  host.onauxclick = (e) => { if ((e.target as HTMLElement).closest('a')) e.preventDefault() }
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
