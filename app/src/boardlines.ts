// Where things are on a board: its arrows, and the part of it in the window.
import type { Place } from './board.ts'

export interface Point { x: number; y: number }
export const SIDES = ['top', 'right', 'bottom', 'left'] as const
export type Side = (typeof SIDES)[number]
/** The window shows the board from `x`, `y` on, `zoom` times as large. */
export interface Camera extends Point { zoom: number }

const ZOOMS = { least: 0.1, most: 3 }
const MARGIN = 40

const OUT: Record<Side, Point> = { top: { x: 0, y: -1 }, right: { x: 1, y: 0 }, bottom: { x: 0, y: 1 }, left: { x: -1, y: 0 } }
export const middle = ({ x, y, width, height }: Place): Point => ({ x: x + width / 2, y: y + height / 2 })

/** The middle of a card's side. */
export function anchor(place: Place, side: Side): Point {
  const { x, y } = middle(place)
  return { x: x + (OUT[side].x * place.width) / 2, y: y + (OUT[side].y * place.height) / 2 }
}

const distance = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y)
export const nearestSide = (place: Place, to: Point): Side =>
  SIDES.reduce((best, side) => (distance(anchor(place, side), to) < distance(anchor(place, best), to) ? side : best))

/** The sides of two cards that look at each other, for an arrow that names none. */
export function facing(from: Place, to: Place): [Side, Side] {
  const [a, b] = [middle(from), middle(to)]
  const [dx, dy] = [b.x - a.x, b.y - a.y]
  const gap = { x: Math.abs(dx) - (from.width + to.width) / 2, y: Math.abs(dy) - (from.height + to.height) / 2 }
  if (gap.x >= gap.y) return dx >= 0 ? ['right', 'left'] : ['left', 'right']
  return dy >= 0 ? ['bottom', 'top'] : ['top', 'bottom']
}

/** A bent line that leaves and comes in straight; gives the place of its label too. */
export function curve(from: Point, fromSide: Side, to: Point, toSide: Side): { path: string; label: Point } {
  const reach = Math.min(150, Math.max(30, distance(from, to) / 2))
  const bend = (at: Point, side: Side) => ({ x: at.x + OUT[side].x * reach, y: at.y + OUT[side].y * reach })
  const [a, b] = [bend(from, fromSide), bend(to, toSide)]
  const half = (axis: 'x' | 'y') => (from[axis] + 3 * a[axis] + 3 * b[axis] + to[axis]) / 8
  return { path: `M${from.x} ${from.y}C${a.x} ${a.y} ${b.x} ${b.y} ${to.x} ${to.y}`, label: { x: half('x'), y: half('y') } }
}

export const toBoard = (camera: Camera, at: Point): Point => ({ x: camera.x + at.x / camera.zoom, y: camera.y + at.y / camera.zoom })

/** Zooms so that what is at `at` in the window stays there. */
export function zoomAt(camera: Camera, at: Point, factor: number): Camera {
  const zoom = Math.min(ZOOMS.most, Math.max(ZOOMS.least, camera.zoom * factor))
  const held = toBoard(camera, at)
  return { x: held.x - at.x / zoom, y: held.y - at.y / zoom, zoom }
}

/** Shows all of the places in a window of this size, not larger than they are. */
export function fitTo(places: Place[], width: number, height: number): Camera {
  if (!places.length) return { x: -width / 2, y: -height / 2, zoom: 1 }
  const left = Math.min(...places.map((p) => p.x))
  const top = Math.min(...places.map((p) => p.y))
  const wide = Math.max(...places.map((p) => p.x + p.width)) - left
  const high = Math.max(...places.map((p) => p.y + p.height)) - top
  const zoom = Math.max(ZOOMS.least, Math.min(1, (width - 2 * MARGIN) / wide, (height - 2 * MARGIN) / high))
  return { x: left + (wide - width / zoom) / 2, y: top + (high - height / zoom) / 2, zoom }
}
