// The menu at the left: the places of the window above, its tools below.
import { byId, el, iconButton } from './dom'
import { tr } from './i18n'
import { screen } from './state'
import * as views from './views'

export interface Entry {
  label: string; sign: string; tip?: string; id?: string
  /** What it shows in place of the notes, or else does. */
  view?: views.View; run?: (button: HTMLElement) => void
}
export interface Actions {
  /** Shows the notes; when they are shown already, their list goes or comes. */
  notes: () => void
  places: Entry[]
  tools: Entry[]
}

const KEY = 'rail'
/** Below this width the names would take the room of the note. */
const narrow = matchMedia('(max-width: 1099px)')
let isSlim = localStorage.getItem(KEY) === 'slim'

function row({ label, sign, tip, id, view, run }: Entry, isOn: boolean): HTMLButtonElement {
  const button = el('button', { title: tr(tip ?? label), onclick: () => (view ? views.show(view) : run!(button)) },
    el('i', { className: `i-${sign}`, ariaHidden: 'true' }), el('span', {}, tr(label)))
  if (id) button.id = id
  if (isOn) button.setAttribute('aria-current', 'true')
  return button
}

function hotRow(entry: Entry) {
  const button = row(entry, views.shownName() === 'tasks')
  button.classList.add('hot-place')
  const { length } = screen.hot.open
  if (length) button.append(el('small', {}, String(length)))
  return button
}

export function draw(actions: Actions) {
  const host = byId('rail')
  const focused = [...host.querySelectorAll('button')].indexOf(document.activeElement as HTMLButtonElement)
  host.classList.toggle('slim', isSlim || narrow.matches)
  narrow.onchange = () => draw(actions)
  const slim = iconButton(isSlim ? 'right' : 'left', tr(isSlim ? 'Show labels' : 'Hide labels'), () => {
    isSlim = !isSlim
    localStorage.setItem(KEY, isSlim ? 'slim' : 'wide')
    draw(actions)
  })
  slim.hidden = narrow.matches
  const [hot, ...places] = actions.places
  const rowOf = (entry: Entry) => row(entry, entry.view !== undefined && entry.view.name === views.shownName())
  host.replaceChildren(
    el('header', {}, el('b', { ariaHidden: 'true' }, 'B'), slim),
    hotRow(hot), el('hr'),
    row({ label: 'Notes', sign: 'note', run: actions.notes }, views.shownName() === null), ...places.map(rowOf),
    el('hr', { className: 'rest' }),
    ...actions.tools.map((entry) => { const button = rowOf(entry); button.classList.add('tool'); return button }))
  host.querySelectorAll('button')[focused]?.focus()
}
