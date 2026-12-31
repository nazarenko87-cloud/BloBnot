// The table: notes by their fields.
import * as api from './api'
import { ask, openMenu, showError } from './dialogs'
import { el, sign } from './dom'
import { countNotes, stamp, tr } from './i18n'
import { change, run, screen, select } from './state'
import { type Column, type Query, fieldNames, fieldOf, rowsOf } from './tablequery'
import type { View } from './views'

const query: Query = {
  text: '', folder: null, filters: new Map(), sort: { kind: 'modified' }, isAscending: false, onlyWithFields: true,
}
/** Columns asked for that no note has a value in yet. */
let added: string[] = []
const folders = el('select')
const chips = el('div', { className: 'chips' })
const count = el('small')
const host = el('div', { className: 'table' })

const isSame = (a: Column, b: Column) =>
  a.kind === b.kind && (a.kind !== 'field' || a.name.toLowerCase() === (b as { name: string }).name.toLowerCase())

function headCell(label: string, column: Column): HTMLElement {
  const isOn = isSame(query.sort, column)
  const button = el('button', { onclick: () => {
    query.isAscending = isOn ? !query.isAscending : column.kind !== 'modified'
    query.sort = column
    table.draw()
  } }, `${label} `, ...(isOn ? [sign(query.isAscending ? 'up' : 'down')] : []))
  const cell = el('th', { scope: 'col' }, button)
  if (isOn) cell.ariaSort = query.isAscending ? 'ascending' : 'descending'
  return cell
}

/** The table is drawn anew also when this failed: it shows what is in the note. */
const save = (card: api.Card, key: string, value: string) =>
  run(() => change(() => api.setField(card.path, key, value.trim())).finally(table.draw))

/** Turns a cell into a line to write in. Enter or leaving it saves, Esc does not. */
function edit(cell: HTMLElement, card: api.Card, key: string) {
  const before = fieldOf(card, key)
  const input = el('input', { type: 'text', value: before, ariaLabel: `${card.title}: ${key}` })
  let isOver = false
  const finish = (isKept: boolean) => {
    if (isOver) return
    isOver = true
    const { value } = input
    cell.replaceChildren(value)
    if (isKept && value.trim() !== before) save(card, key, value)
    else table.draw()
  }
  input.onblur = () => finish(true)
  input.onkeydown = (e) => {
    if (e.isComposing || (e.key !== 'Enter' && e.key !== 'Escape')) return
    e.stopPropagation()
    finish(e.key === 'Enter')
  }
  cell.replaceChildren(input)
  input.select()
}

function filterBy(key: string, value: string) {
  query.filters = new Map(query.filters).set(key.toLowerCase(), value)
  table.draw()
}

function fieldCell(card: api.Card, key: string): HTMLElement {
  if (card.isSecret) return el('td', {}, sign('lock', tr('Secret note')))
  const value = fieldOf(card, key)
  const button = el('button', { className: 'cell', title: tr('Edit value') }, value || '—')
  const cell = el('td', {}, button)
  button.onclick = () => edit(cell, card, key)
  cell.oncontextmenu = (e) => {
    e.preventDefault()
    openMenu(e.clientX, e.clientY, [
      { label: tr('Edit value'), run: () => edit(cell, card, key) },
      ...(value ? [
        { label: tr('Show only {key} = {value}', { key, value }), run: () => filterBy(key, value) },
        { label: tr('Clear value'), run: () => save(card, key, '') },
      ] : []),
    ])
  }
  return cell
}

const row = (card: api.Card, keys: string[]) => el('tr', {},
  el('th', { scope: 'row' }, el('button', { className: 'link', onclick: () => select(card.path) }, card.title)),
  el('td', {}, card.folder), ...keys.map((key) => fieldCell(card, key)), el('td', {}, stamp(card.modified)))

function drawChips() {
  chips.replaceChildren(...[...query.filters].map(([key, value]) => el('button', { title: tr('Clear filter'), onclick: () => {
    query.filters = new Map([...query.filters].filter(([other]) => other !== key))
    table.draw()
  } }, `${key} = ${value} `, sign('close'))))
  chips.hidden = !query.filters.size
}

function drawFolders() {
  const option = (value: string, label: string) => el('option', { value, textContent: label })
  if (query.folder && !screen.folders.some((f) => f.name === query.folder)) query.folder = null
  // A folder cannot have a slash in its name.
  folders.replaceChildren(option('/', tr('All folders')), option('', tr('Root folder')),
    ...screen.folders.map((f) => option(f.name, f.name)))
  folders.value = query.folder ?? '/'
}

async function addColumn() {
  const answer = await ask(tr('Add field'), [{ label: tr('Field name') }], tr('Add'),
    tr('Click its cells to fill them in. A field without values is not kept.'))
  // The file has the name before a colon.
  const name = answer?.[0].replaceAll(':', ' ').trim()
  if (name) added = [...added, name]
  table.draw()
}

export const table: View = {
  name: 'table',
  build(where) {
    const text = el('input', { type: 'search', value: query.text, placeholder: tr('Search titles and fields'), ariaLabel: tr('Search titles and fields') })
    text.oninput = () => { query.text = text.value; table.draw() }
    folders.ariaLabel = tr('Folder')
    folders.onchange = () => { query.folder = folders.value === '/' ? null : folders.value; table.draw() }
    const only = el('input', { type: 'checkbox', checked: query.onlyWithFields })
    only.onchange = () => { query.onlyWithFields = only.checked; table.draw() }
    where.append(el('header', {}, el('h1', {}, tr('Table')), text, folders, el('label', {}, only, tr('Only notes with fields')),
      el('button', { onclick: () => { addColumn().catch(showError) } }, tr('Add field')), count), chips, host)
  },
  draw() {
    // A redraw while a cell is written in would drop what was typed.
    if (host.contains(document.activeElement) && document.activeElement instanceof HTMLInputElement) return
    const cards = rowsOf(screen.notes, query)
    const known = fieldNames(cards)
    const isNew = (name: string) => !known.some((key) => key.toLowerCase() === name.toLowerCase())
    const keys = [...known, ...added.filter(isNew)]
    drawChips()
    drawFolders()
    count.textContent = countNotes(cards.length)
    const [top, left] = [host.scrollTop, host.scrollLeft]
    host.replaceChildren(cards.length
      ? el('table', {}, el('thead', {}, el('tr', {}, headCell(tr('Title'), { kind: 'title' }), headCell(tr('Folder'), { kind: 'folder' }),
        ...keys.map((name) => headCell(name, { kind: 'field', name })), headCell(tr('Modified'), { kind: 'modified' }))),
      el('tbody', {}, ...cards.map((card) => row(card, keys))))
      : el('p', { className: 'empty' }, tr(screen.notes.some((card) => Object.keys(card.fields).length)
        ? 'No notes match.' : 'No notes have fields yet')))
    host.scrollTo(left, top)
  },
}
