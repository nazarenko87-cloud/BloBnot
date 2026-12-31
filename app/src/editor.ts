import { defaultKeymap, history, historyKeymap, indentWithTab } from '@codemirror/commands'
import { markdown, markdownKeymap, markdownLanguage } from '@codemirror/lang-markdown'
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language'
import { SearchCursor, highlightSelectionMatches, openSearchPanel, search, searchKeymap } from '@codemirror/search'
import { Compartment, EditorSelection, EditorState, type Extension } from '@codemirror/state'
import { EditorView, type ViewUpdate, drawSelection, keymap, lineNumbers } from '@codemirror/view'
import { tags } from '@lezer/highlight'
import type { Settings } from './api'
import { tr } from './i18n'
import { livePreview } from './livepreview'

const colours = HighlightStyle.define([
  { tag: tags.heading1, fontSize: '1.45em', fontWeight: '700' },
  { tag: tags.heading2, fontSize: '1.25em', fontWeight: '700' },
  { tag: tags.heading3, fontSize: '1.1em', fontWeight: '700' },
  { tag: tags.heading, fontWeight: '700' },
  { tag: tags.strong, fontWeight: '700' },
  { tag: tags.emphasis, fontStyle: 'italic' },
  { tag: tags.strikethrough, textDecoration: 'line-through' },
  { tag: [tags.link, tags.url], color: 'var(--accent)' },
  { tag: tags.monospace, fontFamily: 'Consolas, monospace' },
  { tag: tags.processingInstruction, color: 'var(--muted)' },
])

const PHRASES = ['Find', 'Replace', 'next', 'previous', 'all', 'replace', 'replace all', 'match case', 'by word', 'regexp',
  'close', 'current match', 'on line', 'replaced $ matches', 'replaced match on line $', 'Go to line', 'go']

/** What the settings change in a text that is open. */
const looks = new Compartment()
const looksOf = (settings: Settings): Extension => [
  settings.lineNumbers ? lineNumbers() : [],
  settings.livePreview ? livePreview : [],
  EditorState.phrases.of(Object.fromEntries(PHRASES.map((phrase) => [phrase, tr(phrase)]))),
  EditorView.contentAttributes.of({ 'aria-label': tr('Text of the note') }),
]
export const applyLooks = (view: EditorView, settings: Settings) =>
  view.dispatch({ effects: looks.reconfigure(looksOf(settings)) })

/** Puts `mark` around every selection, or takes it away again. */
export function toggleMark(mark: string) {
  return (view: EditorView) => {
    const { state } = view
    view.dispatch(state.changeByRange((range) => {
      const [from, to] = [range.from - mark.length, range.to + mark.length]
      const isMarked = from >= 0 && state.sliceDoc(from, range.from) === mark && state.sliceDoc(range.to, to) === mark
      const shift = isMarked ? -mark.length : mark.length
      return {
        changes: isMarked
          ? [{ from, to: range.from }, { from: range.to, to }]
          : [{ from: range.from, insert: mark }, { from: range.to, insert: mark }],
        range: EditorSelection.range(range.anchor + shift, range.head + shift),
      }
    }), { userEvent: 'input' })
    return true
  }
}

/** Puts `sign` at the start of every line with a selection in it. */
export function startLines(view: EditorView, sign: string) {
  const { doc, selection } = view.state
  const starts = new Set(selection.ranges.flatMap(({ from, to }) => {
    const lines = []
    for (let n = doc.lineAt(from).number; n <= doc.lineAt(to).number; n++) lines.push(doc.line(n).from)
    return lines
  }))
  const changes = view.state.changes([...starts].map((from) => ({ from, insert: sign })))
  view.dispatch({ changes, selection: selection.map(changes, 1), userEvent: 'input' })
}

/** Line ends of `text`. A mixed text keeps each stray `\r` as a character. */
const lineEnds = (text: string) => (text.includes('\r\n') && !/(^|[^\r])\n/.test(text) ? '\r\n' : '\n')

/** Whether the last letter typed made an `[[` that nothing closes yet. */
function hasOpenedLink({ state, transactions }: ViewUpdate) {
  const { head, empty } = state.selection.main
  return empty && transactions.some((t) => t.isUserEvent('input.type'))
    && state.sliceDoc(Math.max(0, head - 2), head) === '[[' && state.sliceDoc(head, head + 2) !== ']]'
}

/** The state for a text, which `sliceDoc()` gives back letter for letter. */
export function stateFor(text: string, settings: Settings, onChange: () => void, onOpenLink: () => void): EditorState {
  const ends = lineEnds(text)
  return EditorState.create({
    doc: text,
    extensions: [
      EditorState.lineSeparator.of(ends),
      EditorView.clipboardInputFilter.of((pasted) => pasted.replace(/\r\n?|\n/g, ends)),
      history(), drawSelection(), search({ top: true }), highlightSelectionMatches(),
      looks.of(looksOf(settings)),
      keymap.of([
        { key: 'Mod-b', run: toggleMark('**') }, { key: 'Mod-i', run: toggleMark('*') },
        ...markdownKeymap, ...searchKeymap, ...historyKeymap, ...defaultKeymap, indentWithTab,
      ]),
      markdown({ base: markdownLanguage }), syntaxHighlighting(colours), EditorView.lineWrapping,
      EditorView.contentAttributes.of({ spellcheck: 'true' }),
      EditorView.updateListener.of((update) => {
        if (!update.docChanged) return
        onChange()
        // Not at once: the editor is still busy with this very letter.
        if (hasOpenedLink(update)) queueMicrotask(onOpenLink)
      }),
    ],
  })
}

export const openFind = (view: EditorView) => { view.focus(); openSearchPanel(view) }

/** Selects the first place of `text` in the note. */
export function goTo(view: EditorView, text: string) {
  const place = new SearchCursor(view.state.doc, text, 0, undefined, (s) => s.toLowerCase()).next()
  if (place.done) return
  const { from, to } = place.value
  view.dispatch({ selection: { anchor: from, head: to }, effects: EditorView.scrollIntoView(from, { y: 'center' }) })
}
