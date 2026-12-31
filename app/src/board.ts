// A board as its file has it (jsoncanvas.org), and the ways to change it. A
// change gives a new board; what this program does not know is kept as it is.
import type { Point, Side } from './boardlines.ts'

export interface Place { x: number; y: number; width: number; height: number }
export interface Item extends Place {
  id: string; type: string; color?: string
  /** Of a text, of a note's card, of a link and of a group. */
  text?: string; file?: string; url?: string; label?: string
}
export interface Arrow {
  id: string; fromNode: string; toNode: string; fromSide?: Side; toSide?: Side; label?: string; color?: string
}
export interface Board { nodes: Item[]; edges: Arrow[] }

export const EMPTY: Board = { nodes: [], edges: [] }
/** Places are told in these steps, so that cards line up. */
const GRID = 10
export const NOTE_SIZE = { width: 240, height: 140 }
export const TEXT_SIZE = { width: 220, height: 100 }
const LEAST = { width: 100, height: 50 }
const MAX_UNDO = 100

const newId = () => crypto.randomUUID().replaceAll('-', '').slice(0, 16)
export const snap = (n: number) => Math.round(n / GRID) * GRID

/** Throws when the text is not a board. */
export function parse(text: string): Board {
  const board = JSON.parse(text)
  const { nodes, edges = [] } = board ?? {}
  if (!Array.isArray(nodes) || !Array.isArray(edges)) throw new Error('not a board')
  return { ...board, nodes, edges }
}
export const serialize = (board: Board) => JSON.stringify(board, null, '\t')

/** Those with a place to be shown at. */
export const shownItems = (board: Board) => board.nodes.filter((item) => item && typeof item.id === 'string'
  && [item.x, item.y, item.width, item.height].every(Number.isFinite))
export const itemOf = (board: Board, id: string) => board.nodes.find((item) => item?.id === id)
export const isNote = (item: Item) => item.type === 'file' && /\.md$/i.test(item.file ?? '')

/** A new card with its middle at `at`; gives its id too. */
export function addItem(board: Board, at: Point, item: { type: string; text?: string; file?: string }): [Board, string] {
  const { width, height } = item.type === 'text' ? TEXT_SIZE : NOTE_SIZE
  const id = newId()
  const place = { x: snap(at.x - width / 2), y: snap(at.y - height / 2), width, height }
  return [{ ...board, nodes: [...board.nodes, { id, ...item, ...place }] }, id]
}

export const changeItem = (board: Board, id: string, change: Partial<Item>): Board =>
  ({ ...board, nodes: board.nodes.map((item) => (item?.id === id ? { ...item, ...change } : item)) })

/** Takes cards and arrows off, and the arrows that would hang in the air. */
export const remove = (board: Board, ids: ReadonlySet<string>): Board => ({
  ...board,
  nodes: board.nodes.filter((item) => !ids.has(item?.id)),
  edges: board.edges.filter((arrow) => ![arrow?.id, arrow?.fromNode, arrow?.toNode].some((id) => ids.has(id))),
})

export function move(board: Board, ids: ReadonlySet<string>, dx: number, dy: number): Board {
  const [x, y] = [snap(dx), snap(dy)]
  if (!x && !y) return board
  return { ...board, nodes: board.nodes.map((item) => (ids.has(item?.id) ? { ...item, x: item.x + x, y: item.y + y } : item)) }
}

export function resize(board: Board, id: string, dx: number, dy: number): Board {
  const item = itemOf(board, id)!
  const width = Math.max(LEAST.width, snap(item.width + dx))
  const height = Math.max(LEAST.height, snap(item.height + dy))
  return changeItem(board, id, { width, height })
}

/** Colours cards and arrows; `null` takes the colour off. */
export function colour(board: Board, ids: ReadonlySet<string>, color: string | null): Board {
  const paint = <T extends { id: string; color?: string }>(thing: T): T => {
    if (!ids.has(thing?.id)) return thing
    const { color: _, ...rest } = thing
    return (color ? { ...rest, color } : rest) as T
  }
  return { ...board, nodes: board.nodes.map(paint), edges: board.edges.map(paint) }
}

/** Two cards have one arrow in each direction at most. */
export function connect(board: Board, from: string, fromSide: Side, to: string, toSide: Side): Board {
  if (from === to || board.edges.some((arrow) => arrow?.fromNode === from && arrow.toNode === to)) return board
  return { ...board, edges: [...board.edges, { id: newId(), fromNode: from, fromSide, toNode: to, toSide }] }
}

export function name(board: Board, arrow: string, label: string): Board {
  const edges = board.edges.map((edge) => {
    if (edge?.id !== arrow) return edge
    const { label: _, ...rest } = edge
    return label ? { ...rest, label } : rest
  })
  return { ...board, edges }
}

/** A text as a note: its first line is the title, all of it the note. */
export function noteFrom(text: string): { title: string; body: string } {
  const [first, ...rest] = text.trim().split(/\r?\n/)
  const title = first.replace(/^#+\s*|^[-*]\s+(\[.\]\s*)?|\*\*|`/g, '').trim().slice(0, 80)
  return { title, body: `# ${title}\n\n${rest.join('\n').trim() || (first.length > 80 ? first : '')}\n` }
}

export interface History { past: Board[]; now: Board; future: Board[] }
export const begin = (now: Board): History => ({ past: [], now, future: [] })
export const did = ({ past, now }: History, next: Board): History =>
  ({ past: [...past, now].slice(-MAX_UNDO), now: next, future: [] })
export function undo({ past, now, future }: History): History {
  const last = past.at(-1)
  return last ? { past: past.slice(0, -1), now: last, future: [now, ...future] } : { past, now, future }
}
export function redo({ past, now, future }: History): History {
  const [next, ...rest] = future
  return next ? { past: [...past, now], now: next, future: rest } : { past, now, future }
}
