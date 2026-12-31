import { byId, el, isPhone } from './dom'
import { errorText, tr } from './i18n'

const TOAST_MS = 6000

export function toast(text: string, action?: { label: string; run: () => void }) {
  const box = el('div', { className: 'toast' }, text)
  if (action) box.append(el('button', { textContent: action.label, onclick: () => { box.remove(); action.run() } }))
  byId('toasts').append(box)
  setTimeout(() => box.remove(), TOAST_MS)
}

/** A message that stays until it is closed, for work that goes on. */
export function openStatus(text: string) {
  const box = el('div', { className: 'toast' }, text)
  byId('toasts').append(box)
  return { tell: (next: string) => { box.textContent = next }, close: () => box.remove() }
}

export const showError = (error: unknown) => toast(errorText(error))

/** A window over the page; Esc closes it. Resolves once it is closed. */
export function openDialog(className: string, title: string, ...content: (Node | string)[]) {
  const dialog = el('dialog', { className, ariaLabel: title }, ...content)
  const closed = new Promise<void>((done) => {
    dialog.onclose = () => { dialog.remove(); done() }
  })
  dialog.onpointerdown = (e) => { if (e.target === dialog) dialog.close() }
  document.body.append(dialog)
  dialog.showModal()
  return { dialog, closed }
}

export interface Field { label: string; value?: string; type?: 'password' | 'datetime-local' }

/** Asks for some texts; null when the user went back. */
export async function ask(
  title: string, fields: Field[], confirm: string, note = '', refuse = tr('Cancel'),
): Promise<string[] | null> {
  const inputs = fields.map((f) => el('input', { type: f.type ?? 'text', value: f.value ?? '', required: f.type === 'datetime-local' }))
  let answer: string[] | null = null
  const cancel = el('button', { type: 'button', textContent: refuse })
  const form = el('form', { method: 'dialog' }, el('h2', {}, title), ...(note ? [el('p', {}, note)] : []),
    ...fields.map((f, i) => el('label', {}, f.label, inputs[i])),
    el('footer', {}, cancel, el('button', { className: 'accent', textContent: confirm })))
  form.onsubmit = () => { answer = inputs.map((input) => input.value) }
  const { dialog, closed } = openDialog('ask', title, form)
  cancel.onclick = () => dialog.close()
  if (inputs[0]?.type !== 'datetime-local') inputs[0]?.select()
  await closed
  return answer
}

export const confirmed = async (title: string, note: string, confirm: string, refuse?: string) =>
  (await ask(title, [], confirm, note, refuse)) !== null

export interface Item { label: string; run: () => void; isOn?: boolean }

/** A menu at the bottom of a phone. Resolves once it is closed. */
export function openSheet(items: Item[], heading = '') {
  const { dialog, closed } = openDialog('sheet', heading || tr('More'), ...(heading ? [el('h2', {}, heading)] : []),
    ...items.map((item) => el('button', {
      className: item.isOn ? 'on' : '', textContent: item.label, onclick: () => { dialog.close(); item.run() },
    })))
  return closed
}

/** A menu at a point of the window. Arrows move through it, Esc closes it. */
export function openMenu(x: number, y: number, items: Item[]) {
  if (isPhone()) return void openSheet(items)
  const before = document.activeElement as HTMLElement | null
  const menu = el('div', { className: 'menu', role: 'menu', popover: 'auto' }, ...items.map((item) =>
    el('button', {
      role: 'menuitem', className: item.isOn ? 'on' : '', textContent: item.label,
      onclick: () => { menu.hidePopover(); item.run() },
    })))
  menu.onkeydown = (e) => {
    const step = { ArrowDown: 1, ArrowUp: -1 }[e.key]
    if (!step) return
    e.preventDefault()
    const at = [...menu.children].indexOf(document.activeElement!)
    ;(menu.children[(at + step + items.length) % items.length] as HTMLElement).focus()
  }
  menu.ontoggle = (e) => {
    if ((e as ToggleEvent).newState !== 'closed') return
    if (menu.contains(document.activeElement)) before?.focus()
    menu.remove()
  }
  document.body.append(menu)
  menu.showPopover()
  menu.style.left = `${Math.min(x, innerWidth - menu.offsetWidth - 8)}px`
  menu.style.top = `${Math.min(y, innerHeight - menu.offsetHeight - 8)}px`
  ;(menu.firstElementChild as HTMLElement).focus()
}

/** The menu of a button, right below it. */
export function openMenuUnder(button: HTMLElement, items: Item[]) {
  const place = button.getBoundingClientRect()
  openMenu(place.left, place.bottom + 4, items)
}

/** Lets one of the colours be chosen, by its number, or none. */
export function openColours(x: number, y: number, colours: string[], choose: (colour: number | null) => void) {
  const set = (colour: number | null) => { box.hidePopover(); choose(colour) }
  const box = el('div', { className: 'menu colours', popover: 'auto' },
    ...colours.map((colour, i) => {
      const button = el('button', { className: 'dot', ariaLabel: `${tr('Colour…')} ${i + 1}`, onclick: () => set(i) })
      button.style.background = colour
      return button
    }), el('button', { onclick: () => set(null) }, tr('Clear')))
  box.ontoggle = (e) => { if ((e as ToggleEvent).newState === 'closed') box.remove() }
  document.body.append(box)
  box.showPopover()
  box.style.left = `${Math.min(x, innerWidth - box.offsetWidth - 8)}px`
  box.style.top = `${Math.min(y, innerHeight - box.offsetHeight - 8)}px`
}
