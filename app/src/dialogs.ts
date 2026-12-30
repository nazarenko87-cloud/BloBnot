import { byId, el } from './dom'

const TOAST_MS = 6000

export function toast(text: string, action?: { label: string; run: () => void }) {
  const box = el('div', { className: 'toast' }, text)
  if (action) box.append(el('button', { textContent: action.label, onclick: () => { box.remove(); action.run() } }))
  byId('toasts').append(box)
  setTimeout(() => box.remove(), TOAST_MS)
}

export const showError = (error: unknown) => toast(String(error))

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

export interface Field { label: string; value?: string; isPassword?: boolean }

/** Asks for some texts; null when the user went back. */
export async function ask(title: string, fields: Field[], confirm: string, note = ''): Promise<string[] | null> {
  const inputs = fields.map((f) => el('input', { type: f.isPassword ? 'password' : 'text', value: f.value ?? '' }))
  let answer: string[] | null = null
  const cancel = el('button', { type: 'button', textContent: 'Отмена' })
  const form = el('form', { method: 'dialog' }, el('h2', {}, title), ...(note ? [el('p', {}, note)] : []),
    ...fields.map((f, i) => el('label', {}, f.label, inputs[i])),
    el('footer', {}, cancel, el('button', { className: 'accent', textContent: confirm })))
  form.onsubmit = () => { answer = inputs.map((input) => input.value) }
  const { dialog, closed } = openDialog('ask', title, form)
  cancel.onclick = () => dialog.close()
  inputs[0]?.select()
  await closed
  return answer
}

export const confirmed = async (title: string, note: string, confirm: string) =>
  (await ask(title, [], confirm, note)) !== null

export interface Item { label: string; run: () => void; isOn?: boolean }

/** A menu at a point of the window. Arrows move through it, Esc closes it. */
export function openMenu(x: number, y: number, items: Item[]) {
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
