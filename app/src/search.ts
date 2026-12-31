import * as api from './api'
import { openDialog, showError } from './dialogs'
import { el } from './dom'
import { stamp, tr } from './i18n'
import { secretText } from './signs'

export interface Choice { path: string; title: string; text: string | null }

/** Search over all notes. Gives the chosen one and the words found in its text. */
export async function chooseNote(): Promise<Choice | null> {
  let found: api.Found[] = []
  let at = 0
  let asked = 0
  let choice: Choice | null = null

  const input = el('input', { type: 'text', placeholder: tr('Search titles and texts…'), ariaLabel: tr('Search notes') })
  const list = el('ul', { id: 'found', role: 'listbox' })
  const hint = el('p', { className: 'hint' }, tr('↑ ↓ to choose  ·  Enter to open  ·  Esc to close'))
  input.setAttribute('role', 'combobox')
  input.setAttribute('aria-controls', 'found')
  input.setAttribute('aria-expanded', 'true')
  const { dialog, closed } = openDialog('search', tr('Search notes'), input, list, hint)

  const open = (note: api.Found | undefined) => {
    if (!note) return
    choice = { path: note.path, title: note.title, text: note.excerpt?.[1] ?? null }
    dialog.close()
  }
  const point = (to: number) => {
    list.children[at]?.setAttribute('aria-selected', 'false')
    at = Math.max(0, Math.min(to, found.length - 1))
    const row = found.length ? list.children[at] : null
    row?.setAttribute('aria-selected', 'true')
    row?.scrollIntoView({ block: 'nearest' })
    input.setAttribute('aria-activedescendant', row?.id ?? '')
  }
  const row = (note: api.Found, i: number) => {
    const text = note.isSecret ? secretText() : note.excerpt
      ? [note.excerpt[0], el('mark', {}, note.excerpt[1]), note.excerpt[2]] : []
    const place = [note.folder, stamp(note.modified)].filter(Boolean).join(' · ')
    return el('li', { id: `found-${i}`, role: 'option', onclick: () => open(note) },
      el('strong', {}, note.title), el('small', {}, place), el('p', {}, ...text))
  }
  const look = async () => {
    const mine = ++asked
    const answer = await api.search(input.value)
    // An answer to an earlier word may come after the newer one.
    if (mine !== asked) return
    found = answer
    list.replaceChildren(...(found.length ? found.map(row) : [el('li', { className: 'empty' }, tr('Nothing found'))]))
    point(0)
  }
  input.oninput = () => { look().catch(showError) }
  input.onkeydown = (e) => {
    if (e.isComposing) return
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') point(at + (e.key === 'ArrowDown' ? 1 : -1))
    else if (e.key === 'Enter') void look().then(() => open(found[at]), showError)
    else return
    e.preventDefault()
  }
  look().catch(showError)
  await closed
  return choice
}
