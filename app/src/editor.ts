import { defaultKeymap, history, historyKeymap, indentWithTab } from '@codemirror/commands'
import { markdown, markdownKeymap } from '@codemirror/lang-markdown'
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language'
import { SearchCursor, highlightSelectionMatches, openSearchPanel, search, searchKeymap } from '@codemirror/search'
import { EditorSelection, EditorState } from '@codemirror/state'
import { EditorView, drawSelection, keymap, lineNumbers } from '@codemirror/view'
import { tags } from '@lezer/highlight'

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

const words = EditorState.phrases.of({
  Find: 'Найти', Replace: 'Заменить на', next: 'дальше', previous: 'назад', all: 'все', replace: 'заменить',
  'replace all': 'заменить все', 'match case': 'с учётом регистра', 'by word': 'слово целиком', regexp: 'шаблон',
  close: 'закрыть', 'current match': 'найдено', 'on line': 'в строке', 'replaced $ matches': 'заменено: $',
  'replaced match on line $': 'заменено в строке $', 'Go to line': 'К строке', go: 'перейти',
})

/** Puts `mark` around every selection, or takes it away again. */
function toggleMark(mark: string) {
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

/** Line ends of `text`. A mixed text keeps each stray `\r` as a character. */
const lineEnds = (text: string) => (text.includes('\r\n') && !/(^|[^\r])\n/.test(text) ? '\r\n' : '\n')

/** The state for a text, which `sliceDoc()` gives back letter for letter. */
export function stateFor(text: string, withNumbers: boolean, onChange: () => void): EditorState {
  const ends = lineEnds(text)
  return EditorState.create({
    doc: text,
    extensions: [
      EditorState.lineSeparator.of(ends),
      EditorView.clipboardInputFilter.of((pasted) => pasted.replace(/\r\n?|\n/g, ends)),
      history(), drawSelection(), search({ top: true }), highlightSelectionMatches(), words,
      withNumbers ? lineNumbers() : [],
      keymap.of([
        { key: 'Mod-b', run: toggleMark('**') }, { key: 'Mod-i', run: toggleMark('*') },
        ...markdownKeymap, ...searchKeymap, ...historyKeymap, ...defaultKeymap, indentWithTab,
      ]),
      markdown(), syntaxHighlighting(colours), EditorView.lineWrapping,
      EditorView.contentAttributes.of({ spellcheck: 'true', 'aria-label': 'Текст заметки' }),
      EditorView.updateListener.of((update) => { if (update.docChanged) onChange() }),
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
