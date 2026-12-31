// The surface of a board, and what the mouse and the keys do on it.
import { type Board, EMPTY, type Place, changeItem, connect, isNote, itemOf, move, remove, resize, shownItems } from './board'
import { arrowElement, arrowhead, cardElement, place, svg } from './boardcards'
import { type Camera, type Point, type Side, anchor, fitTo, nearestSide, toBoard, zoomAt } from './boardlines'
import { el } from './dom'
import { tr } from './i18n'
import { screen } from './state'

export interface Actions {
  /** The user changed the board. */
  change: (next: Board) => void
  /** A text is being typed. */
  typed: () => void
  openNote: (path: string) => void
  /** Asks which note a card without one is for. */
  relink: (id: string) => void
  addText: (at: Point) => void
  nameArrow: (id: string) => void
  /** The menu of what is chosen, or of an empty place. */
  menu: (at: Point, x: number, y: number) => void
  zoomed: (zoom: number) => void
}

type Gesture = { from: Point; isMoved: boolean } & (
  | { kind: 'pan'; camera: Camera }
  | { kind: 'move'; only: string | null }
  | { kind: 'size'; id: string }
  | { kind: 'link'; id: string; side: Side })

const SHAKE = 4
const WHEEL = 0.0015
const NUDGE = 10
const ZOOM_STEP = 1.25

const arrows = svg('svg', {})
const cards = el('div')
const layer = el('div', { className: 'layer' })
layer.append(arrows, cards)
export const surface = el('div', { className: 'board', tabIndex: 0 }, layer)

let actions: Actions
let board = EMPTY
/** The board while something is dragged over it. */
let draft: Board | null = null
let camera: Camera = { x: 0, y: 0, zoom: 1 }
let gesture: Gesture | null = null
let editor: { id: string; input: HTMLTextAreaElement } | null = null
export let chosen: ReadonlySet<string> = new Set()

export const isBusy = () => gesture !== null || editor !== null
const point = (e: MouseEvent): Point => {
  const { left, top } = surface.getBoundingClientRect()
  return { x: e.clientX - left, y: e.clientY - top }
}
export const middle = () => toBoard(camera, { x: surface.clientWidth / 2, y: surface.clientHeight / 2 })

/** The board with what is being typed right now. */
export const withTyped = (now: Board) => (editor && itemOf(now, editor.id) ? changeItem(now, editor.id, { text: editor.input.value }) : now)

export function show(next: Board, isOther = false) {
  board = next
  if (isOther) chosen = new Set()
  const there = new Set([...next.nodes, ...next.edges].map((thing) => thing?.id))
  chosen = new Set([...chosen].filter((id) => there.has(id)))
  paint()
  if (isOther) fit()
}

export function choose(ids: Iterable<string>) {
  chosen = new Set(ids)
  // The cards stay the same elements: the browser counts no double click on others.
  for (const card of cards.querySelectorAll<HTMLElement>('.card')) card.classList.toggle('chosen', chosen.has(card.dataset.id!))
  for (const arrow of arrows.querySelectorAll<SVGGElement>('[data-arrow]')) arrow.classList.toggle('chosen', chosen.has(arrow.dataset.arrow!))
}

function paint() {
  // The card with the cursor in it stays as it is until the text is done.
  if (editor) return
  const notes = new Map(screen.notes.map((note) => [note.path, note]))
  const focused = cards.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.id : null
  const items = shownItems(board)
  // Frames of other programs lie under the cards.
  const inOrder = [...items.filter((item) => item.type === 'group'), ...items.filter((item) => item.type !== 'group')]
  cards.replaceChildren(...inOrder.map((item) => cardElement(item, notes.get(item.file ?? ''), chosen.has(item.id))))
  if (focused) element(focused)?.focus({ preventScroll: true })
  paintArrows(board)
}

const element = (id: string) => cards.querySelector<HTMLElement>(`[data-id="${CSS.escape(id)}"]`)

function paintArrows(now: Board, loose: Node[] = []) {
  const places = new Map(shownItems(now).map((item) => [item.id, item]))
  const shown = now.edges.flatMap((arrow) => {
    const [from, to] = [places.get(arrow?.fromNode), places.get(arrow?.toNode)]
    return from && to ? [arrowElement(arrow, from, to, chosen.has(arrow.id))] : []
  })
  arrows.replaceChildren(arrowhead(), ...shown, ...loose)
}

function look(next: Camera) {
  camera = next
  layer.style.transform = `scale(${camera.zoom}) translate(${-camera.x}px, ${-camera.y}px)`
  surface.style.backgroundSize = `${24 * camera.zoom}px ${24 * camera.zoom}px`
  surface.style.backgroundPosition = `${-camera.x * camera.zoom}px ${-camera.y * camera.zoom}px`
  actions.zoomed(camera.zoom)
}
export const fit = () => look(fitTo(shownItems(board), surface.clientWidth, surface.clientHeight))
export const zoom = (steps: number) =>
  look(zoomAt(camera, { x: surface.clientWidth / 2, y: surface.clientHeight / 2 }, ZOOM_STEP ** steps))

/** A copy of all that is drawn, and the place it takes; null for an empty board. */
export function drawn(): { copy: HTMLElement; place: Place } | null {
  finish()
  const items: Place[] = shownItems(board)
  if (!items.length) return null
  const all = arrows.querySelector('[data-arrow]') ? [...items, arrows.getBBox()] : items
  const [x, y] = [Math.min(...all.map((p) => p.x)), Math.min(...all.map((p) => p.y))]
  const width = Math.max(...all.map((p) => p.x + p.width)) - x
  const height = Math.max(...all.map((p) => p.y + p.height)) - y
  const copy = layer.cloneNode(true) as HTMLElement
  for (const handle of copy.querySelectorAll('.port, .corner, .hit')) handle.remove()
  for (const thing of copy.querySelectorAll('.chosen')) thing.classList.remove('chosen')
  return { copy, place: { x, y, width, height } }
}

/** Lets the text of a card be typed; the change is told when it is done. */
export function edit(id: string) {
  finish()
  const item = itemOf(board, id)
  const card = element(id)
  if (item?.type !== 'text' || !card) return
  const input = el('textarea', { value: item.text ?? '', ariaLabel: tr('Text of the card'), oninput: () => actions.typed(), onblur: () => {
    // Another window in front does not end the typing.
    if (document.hasFocus()) finish()
  } })
  input.onkeydown = (e) => {
    if (e.key === 'Escape' || (e.key === 'Enter' && e.ctrlKey)) { e.preventDefault(); surface.focus() }
    e.stopPropagation()
  }
  editor = { id, input }
  card.querySelector('.inside')!.replaceChildren(input)
  input.focus()
}

/** Ends the typing; a card left without a text goes away. */
export function finish() {
  if (!editor) return
  const { id, input } = editor
  editor = null
  const text = input.value.trim() ? input.value : null
  if (text === null) actions.change(remove(board, new Set([id])))
  else if (text !== itemOf(board, id)?.text) actions.change(changeItem(board, id, { text }))
  else paint()
}

function open(id: string) {
  const item = itemOf(board, id)
  if (!item) return
  if (item.type === 'text') edit(id)
  else if (isNote(item)) {
    if (screen.notes.some((note) => note.path === item.file)) actions.openNote(item.file!)
    else actions.relink(id)
  }
}

/** What lies at a place of the window: a card, or an arrow. */
function hit(e: MouseEvent): string | null {
  const target = document.elementFromPoint(e.clientX, e.clientY)
  return target?.closest<HTMLElement>('.card')?.dataset.id ?? target?.closest<SVGGElement>('[data-arrow]')?.dataset.arrow ?? null
}

function press(e: PointerEvent) {
  const target = e.target as HTMLElement
  if (target === editor?.input || e.button > 1) return
  finish()
  const from = { x: e.clientX, y: e.clientY }
  // The card may be a new one by now.
  const id = hit(e)
  const item = id === null ? undefined : itemOf(board, id)
  surface.setPointerCapture(e.pointerId)
  if (e.button === 1) e.preventDefault()
  if (e.button === 1 || id === null) {
    if (e.button === 0 && !e.shiftKey && chosen.size) choose([])
    gesture = { kind: 'pan', from, camera, isMoved: false }
  } else if (item && target.dataset.side) gesture = { kind: 'link', from, id, side: target.dataset.side as Side, isMoved: false }
  else if (item && target.classList.contains('corner')) gesture = { kind: 'size', from, id, isMoved: false }
  else {
    const isMore = e.shiftKey || e.ctrlKey
    const wasChosen = chosen.has(id)
    if (isMore) choose(wasChosen ? [...chosen].filter((other) => other !== id) : [...chosen, id])
    else if (!wasChosen) choose([id])
    if (item) gesture = { kind: 'move', from, only: !isMore && wasChosen ? id : null, isMoved: false }
  }
  surface.focus({ preventScroll: true })
}

function drag(e: PointerEvent) {
  if (!gesture) return
  const [dx, dy] = [e.clientX - gesture.from.x, e.clientY - gesture.from.y]
  if (!gesture.isMoved && Math.hypot(dx, dy) < SHAKE) return
  gesture.isMoved = true
  const [x, y] = [dx / camera.zoom, dy / camera.zoom]
  if (gesture.kind === 'pan') {
    surface.classList.add('panned')
    return look({ ...camera, x: gesture.camera.x - x, y: gesture.camera.y - y })
  }
  if (gesture.kind === 'link') return paintLink(gesture.id, gesture.side, e)
  draft = gesture.kind === 'move' ? move(board, chosen, x, y) : resize(board, gesture.id, x, y)
  for (const item of shownItems(draft)) {
    const card = element(item.id)
    if (card) place(card, item)
  }
  paintArrows(draft)
}

function paintLink(id: string, side: Side, e: PointerEvent) {
  const start = anchor(itemOf(board, id)!, side)
  const end = toBoard(camera, point(e))
  paintArrows(board, [svg('path', { d: `M${start.x} ${start.y}L${end.x} ${end.y}`, class: 'line loose', 'marker-end': 'url(#arrowhead)' })])
}

function drop(e: PointerEvent) {
  const done = gesture
  const next = draft
  stop()
  if (!done) return
  if (!done.isMoved) {
    if (done.kind === 'move' && done.only) choose([done.only])
    return
  }
  if (done.kind === 'link') {
    const to = itemOf(board, hit(e) ?? '')
    if (to) {
      const joined = connect(board, done.id, done.side, to.id, nearestSide(to, toBoard(camera, point(e))))
      if (joined !== board) return actions.change(joined)
    }
    paint()
  } else if (next && next !== board) actions.change(next)
}

/** Lets go of what is dragged; it goes back unless it is told to change. */
function stop() {
  gesture = null
  draft = null
  surface.classList.remove('panned')
}

function onKey(e: KeyboardEvent) {
  if (editor) return
  const focused = (e.target as HTMLElement).closest<HTMLElement>('.card')?.dataset.id
  const nudges: Record<string, [number, number]> = {
    ArrowLeft: [-NUDGE, 0], ArrowRight: [NUDGE, 0], ArrowUp: [0, -NUDGE], ArrowDown: [0, NUDGE],
  }
  if (e.key === 'Escape') { if (gesture) { stop(); paint() } else choose([]) }
  else if (e.ctrlKey && e.code === 'KeyA') choose(shownItems(board).filter((item) => item.type !== 'group').map((item) => item.id))
  else if ((e.key === 'Delete' || e.key === 'Backspace') && chosen.size) actions.change(remove(board, chosen))
  else if (e.key === 'Enter' && (focused || chosen.size === 1)) open(focused ?? [...chosen][0])
  else if (e.key === ' ' && focused) choose([focused])
  else if (e.key in nudges && chosen.size) actions.change(move(board, chosen, ...nudges[e.key]))
  else return
  e.preventDefault()
}

export function setUp(given: Actions) {
  actions = given
  surface.onpointerdown = press
  // Else the browser gives the focus to the card, and a drag selects texts.
  surface.onmousedown = (e) => { if (e.target !== editor?.input) e.preventDefault() }
  surface.onpointermove = drag
  surface.onpointerup = drop
  surface.onpointercancel = () => { stop(); paint() }
  surface.onkeydown = onKey
  surface.ondblclick = (e) => {
    if (e.target === editor?.input) return
    const id = hit(e)
    if (id === null) actions.addText(toBoard(camera, point(e)))
    else if (itemOf(board, id)) open(id)
    else actions.nameArrow(id)
  }
  surface.oncontextmenu = (e) => {
    if (e.target === editor?.input) return
    e.preventDefault()
    e.stopPropagation()
    const id = hit(e)
    if (id === null) choose([])
    else if (!chosen.has(id)) choose([id])
    actions.menu(toBoard(camera, point(e)), e.clientX, e.clientY)
  }
  surface.addEventListener('wheel', (e) => {
    // A long text in the open editor scrolls by itself.
    if (e.target === editor?.input && !e.ctrlKey) return
    e.preventDefault()
    look(zoomAt(camera, point(e), Math.exp(-e.deltaY * WHEEL)))
  }, { passive: false })
}
