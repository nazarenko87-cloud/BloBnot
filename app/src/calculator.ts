// The window of the calculator, with its converter.
import { Calculator, type Key, formatDisplay, formatNumber } from './calc'
import { openDialog, toast } from './dialogs'
import { el, iconButton } from './dom'
import { tr } from './i18n'
import * as pane from './pane'
import { redraw } from './state'
import { CATEGORIES, type Category, convert } from './units'
import * as views from './views'

const MEMORY: Key[] = ['MC', 'MR', 'M+', 'M-', 'MS']
const KEYS = [
  '%', 'CE', 'C', 'BS', '1/x', 'x2', 'sqrt', '/', '7', '8', '9', '*',
  '4', '5', '6', '-', '1', '2', '3', '+', 'neg', '0', '.', '=',
] as Key[]
const SIGNS: Partial<Record<Key, string>> = {
  BS: '⌫', '1/x': '¹⁄ₓ', x2: 'x²', sqrt: '√', '/': '÷', '*': '×', '-': '−', neg: '±',
}
const TYPED: Record<string, Key> = {
  Enter: '=', '=': '=', Backspace: 'BS', Delete: 'CE', ',': '.', '.': '.', '+': '+', '-': '-', '*': '*', '/': '/', '%': '%',
}

/** The numbers stay for the next time the calculator is opened. */
const calculator = new Calculator()

/** What the window shows now, and the text it can put into a note. */
interface Mode { content: HTMLElement; result: () => string | null; onKey: (e: KeyboardEvent) => void }

function standard(): Mode {
  const above = el('small')
  const display = el('output')
  const memory = el('small')
  const draw = () => {
    above.textContent = calculator.expression || ' '
    display.textContent = calculator.hasError ? tr(calculator.display) : calculator.display
    memory.textContent = calculator.memory === null ? '' : `M ${formatDisplay(formatNumber(calculator.memory))}`
  }
  const press = (key: Key) => { calculator.press(key); draw() }
  const button = (key: Key) => {
    const made = el('button', { onclick: () => press(key), className: key === '=' ? 'accent' : /^[\d.]$/.test(key) ? 'digit' : '' }, SIGNS[key] ?? key)
    made.dataset.key = key
    return made
  }
  draw()
  return {
    content: el('div', { className: 'standard' }, el('div', { className: 'shown' }, above, display, memory),
      el('div', { className: 'keys memory' }, ...MEMORY.map(button)), el('div', { className: 'keys' }, ...KEYS.map(button))),
    result: () => calculator.plain,
    onKey: (e) => {
      const key = /^\d$/.test(e.key) ? (e.key as Key) : TYPED[e.key]
      if (!key || e.ctrlKey || e.altKey) return
      // Enter would press the button that has the focus as well.
      e.preventDefault()
      press(key)
    },
  }
}

function converter(category: Category): Mode {
  const units = (value: string) => {
    const select = el('select', { ariaLabel: tr('Unit') },
      ...Object.keys(category.units).map((unit) => el('option', { value: unit, textContent: tr(unit) })))
    select.value = value
    select.onchange = () => draw()
    return select
  }
  const [from, to] = [units(category.from), units(category.to)]
  const input = el('input', { type: 'text', inputMode: 'decimal', value: category.sample, ariaLabel: tr(category.name) })
  const output = el('output')
  const result = () => {
    const n = Number(input.value.trim().replace(/\s/g, '').replace(',', '.') || NaN)
    return Number.isNaN(n) ? null : formatNumber(convert(category, n, from.value, to.value))
  }
  const draw = () => { const shown = result(); output.textContent = shown === null ? '—' : formatDisplay(shown) }
  const swap = () => { [from.value, to.value] = [to.value, from.value]; draw() }
  input.oninput = draw
  draw()
  return {
    content: el('div', { className: 'converter' }, input, from, iconButton('sort', tr('Swap'), swap), output, to,
      el('small', {}, category.note ? tr(category.note) : tr('Converted offline, no internet needed'))),
    result: () => { const shown = result(); return shown === null ? null : `${shown} ${tr(to.value)}` },
    onKey: () => {},
  }
}

export function openCalculator() {
  const host = el('div')
  let mode: Mode
  const show = (category: Category | null, button: HTMLElement) => {
    mode = category ? converter(category) : standard()
    host.replaceChildren(mode.content)
    modes.querySelector('[aria-current]')?.removeAttribute('aria-current')
    button.setAttribute('aria-current', 'true')
  }
  const modeButton = (name: string, category: Category | null) => {
    const button = el('button', { onclick: () => show(category, button) }, tr(name))
    return button
  }
  const modes = el('nav', {}, modeButton('Standard', null), ...CATEGORIES.map((c) => modeButton(c.name, c)))
  const insert = () => {
    const text = mode.result()
    if (text === null) return toast(tr('Nothing to insert'))
    dialog.close()
    views.show(null)
    pane.insert(text)
    redraw()
    toast(tr('Inserted {text}', { text }))
  }
  const { dialog } = openDialog('calculator', tr('Calculator'), modes, host, el('footer', {},
    el('button', { onclick: insert, disabled: !pane.isShown() }, tr('Insert into note')),
    el('button', { onclick: () => dialog.close() }, tr('Close'))))
  dialog.onkeydown = (e) => mode.onKey(e)
  const first = modes.firstElementChild as HTMLElement
  show(null, first)
  first.focus()
}
