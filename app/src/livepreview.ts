// Formatted text while writing: the signs of Markdown show only on the lines
// the caret is on.
import { syntaxTree } from '@codemirror/language'
import type { Range } from '@codemirror/state'
import { Decoration, type DecorationSet, EditorView, ViewPlugin, type ViewUpdate, WidgetType } from '@codemirror/view'
import type { SyntaxNodeRef } from '@lezer/common'
import { fieldLines } from './marks'
import { isSticker, pictureSource } from './pictures'

const WIKI = /\[\[(?:[^\]|#]+\|)?([^\]|]+)\]\]/g
const PICTURE = /^!\[([^\]]*)\]\(([^)\s]+)\)$/
/** Fields at the top are looked for in so many lines. */
const MAX_FIELD_LINES = 200

class Picture extends WidgetType {
  constructor(readonly target: string, readonly source: string, readonly label: string) { super() }
  eq(other: Picture) { return other.target === this.target && other.label === this.label }
  toDOM(view: EditorView) {
    const picture = document.createElement('img')
    picture.alt = this.label
    picture.className = isSticker(this.target) ? 'sticker' : ''
    // Its height is known only now.
    picture.onload = () => view.requestMeasure()
    picture.src = this.source
    return picture
  }
  ignoreEvent() { return false }
}

const hidden = Decoration.replace({})
const noteLink = Decoration.mark({ class: 'cm-note-link' })
const field = Decoration.line({ class: 'cm-field' })

function decorate(view: EditorView): DecorationSet {
  const { state } = view
  const { doc } = state
  const found: Range<Decoration>[] = []
  const written = new Set<number>()
  if (view.hasFocus) {
    for (const { from, to } of state.selection.ranges) {
      for (let n = doc.lineAt(from).number, last = doc.lineAt(to).number; n <= last; n++) written.add(n)
    }
  }
  const top = doc.iterLines(1, Math.min(doc.lines, MAX_FIELD_LINES) + 1)
  const fields = fieldLines([...top])
  const isPlain = (at: number) => {
    const { number } = doc.lineAt(at)
    return number <= fields || written.has(number)
  }
  const hide = (from: number, to: number) => {
    if (from < to && to <= doc.lineAt(from).to && !isPlain(from)) found.push(hidden.range(from, to))
  }
  for (let n = 1; n <= fields; n++) found.push(field.range(doc.line(n).from))
  for (const { from, to } of view.visibleRanges) {
    syntaxTree(state).iterate({ from, to, enter: (node) => enter(node, state.sliceDoc.bind(state), hide, isPlain, found) })
    for (const link of doc.sliceString(from, to).matchAll(WIKI)) {
      const start = from + link.index
      const end = start + link[0].length
      hide(start, end - 2 - link[1].length)
      if (!isPlain(start)) found.push(noteLink.range(end - 2 - link[1].length, end - 2))
      hide(end - 2, end)
    }
  }
  return Decoration.set(found, true)
}

/** Hides the signs of one part of the text; false when there is nothing in it to look at. */
function enter(
  node: SyntaxNodeRef, slice: (from: number, to: number) => string, hide: (from: number, to: number) => void,
  isPlain: (at: number) => boolean, found: Range<Decoration>[],
): boolean {
  if (node.name === 'FencedCode' || node.name === 'CodeBlock') return false
  if (node.name === 'Image') {
    const text = PICTURE.exec(slice(node.from, node.to))
    const source = text && pictureSource(text[2])
    if (source && !isPlain(node.from)) {
      found.push(Decoration.replace({ widget: new Picture(text[2], source, text[1]) }).range(node.from, node.to))
    }
    return false
  }
  if (node.name === 'Link') {
    // Without an address it is only text in brackets.
    if (!node.node.getChild('URL')) return false
    const [open, close] = node.node.getChildren('LinkMark')
    hide(open.from, open.to)
    hide(close.from, node.to)
  } else if (node.name === 'HeaderMark' && slice(node.from, node.to).startsWith('#')) {
    hide(node.from, node.to + (slice(node.to, node.to + 1) === ' ' ? 1 : 0))
  } else if (node.name === 'EmphasisMark' || node.name === 'StrikethroughMark' || node.name === 'CodeMark') {
    hide(node.from, node.to)
  }
  return true
}

export const livePreview = ViewPlugin.fromClass(class {
  marks: DecorationSet
  constructor(view: EditorView) { this.marks = decorate(view) }
  update(update: ViewUpdate) {
    const isParsed = syntaxTree(update.startState) !== syntaxTree(update.state)
    if (update.docChanged || update.viewportChanged || update.selectionSet || update.focusChanged || isParsed) {
      this.marks = decorate(update.view)
    }
  }
}, { decorations: (plugin) => plugin.marks })
