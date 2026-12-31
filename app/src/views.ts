// What can stand in place of the notes: the overview, tasks, table, graph and boards.
import { byId } from './dom'

export interface View {
  name: 'overview' | 'tasks' | 'table' | 'graph' | 'boards'
  /** Makes the parts that stay while the view is open. */
  build: (host: HTMLElement) => void
  /** Shows the notes as they are now. */
  draw: () => void
  leave?: () => void
  /** Writes what was changed in it. Runs in the queue. */
  save?: () => Promise<void>
}

let shown: View | null = null
/** Makes room for a view, or for the notes again. */
let place = (_view: View | null) => {}
export const setUp = (placed: typeof place) => { place = placed }
export const shownName = () => shown?.name ?? null

export function show(view: View | null) {
  if (view === shown) return
  shown?.leave?.()
  shown = view
  const host = byId('view')
  host.replaceChildren()
  host.hidden = !view
  place(view)
  view?.build(host)
  view?.draw()
}

/** Makes the open view anew, as after a change of language. */
export function rebuild() {
  const view = shown
  show(null)
  show(view)
}

export const draw = () => shown?.draw()
export const save = async () => shown?.save?.()
