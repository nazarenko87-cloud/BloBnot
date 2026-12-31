// Which notes the table shows, and in what order.
import type { Card } from './api'

export type Column = { kind: 'title' | 'folder' | 'modified' } | { kind: 'field'; name: string }
export interface Query {
  text: string
  /** Only this folder ('' is the root); null for all. */
  folder: string | null
  /** Field in lower case and the value it must have. */
  filters: Map<string, string>
  sort: Column; isAscending: boolean; onlyWithFields: boolean
}

export function fieldOf(card: Card, name: string): string {
  const wanted = name.toLowerCase()
  return Object.entries(card.fields).find(([key]) => key.toLowerCase() === wanted)?.[1] ?? ''
}

/** The number a value is ("4", "12.5", "4,5"), else null. */
const numberIn = (text: string) => {
  const n = Number(text.trim().replace(',', '.') || NaN)
  return Number.isNaN(n) ? null : n
}

const collator = new Intl.Collator(undefined, { numeric: true })
/** Numbers by value, before all other texts. */
export function compareValues(a: string, b: string): number {
  const [x, y] = [numberIn(a), numberIn(b)]
  if (x !== null && y !== null) return x - y
  return Number(x === null) - Number(y === null) || collator.compare(a, b)
}

const cell = (card: Card, column: Column) =>
  column.kind === 'title' ? card.title : column.kind === 'folder' ? card.folder : column.kind === 'field' ? fieldOf(card, column.name) : ''

export function rowsOf(cards: Card[], query: Query): Card[] {
  const text = query.text.trim().toLowerCase()
  const isShown = (card: Card) => {
    const values = Object.values(card.fields)
    if (query.onlyWithFields && !values.length) return false
    if (query.folder !== null && card.folder !== query.folder) return false
    if ([...query.filters].some(([key, value]) => fieldOf(card, key).toLowerCase() !== value.toLowerCase())) return false
    return !text || [card.title, ...values].some((value) => value.toLowerCase().includes(text))
  }
  const compare = (a: Card, b: Card) => {
    const way = query.isAscending ? 1 : -1
    if (query.sort.kind === 'modified') return way * (a.modified - b.modified) || collator.compare(a.title, b.title)
    const [x, y] = [cell(a, query.sort), cell(b, query.sort)]
    // Empty cells stay last whichever way the column is sorted.
    if (!x !== !y) return x ? -1 : 1
    return way * compareValues(x, y) || collator.compare(a.title, b.title)
  }
  return cards.filter(isShown).sort(compare)
}

/** The fields of these notes, each once whatever its case, the most used first. */
export function fieldNames(cards: Card[]): string[] {
  const found = new Map<string, { name: string; count: number }>()
  for (const name of cards.flatMap((card) => Object.keys(card.fields))) {
    const known = found.get(name.toLowerCase())
    if (known) known.count++
    else found.set(name.toLowerCase(), { name, count: 1 })
  }
  return [...found.values()].sort((a, b) => b.count - a.count || collator.compare(a.name, b.name)).map((f) => f.name)
}
