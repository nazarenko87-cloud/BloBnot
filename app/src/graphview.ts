// The graph of links between notes, drawn on a canvas.
import { el } from './dom'
import { type Body, startOf, step } from './graphlayout'
import { tr } from './i18n'
import { screen, select } from './state'
import { folderColour } from './theme'
import type { View } from './views'

interface Node extends Body { path: string; title: string; glyph: string | null; colour: string | null; degree: number }

const REST_ENERGY = 0.05
const MAX_STEPS = 900
const HIT_RADIUS = 16
/** A second click within this time pins the note instead of opening it. */
const DOUBLE_CLICK_MS = 250
/** So many notes at most have their names shown all the time. */
const MAX_NAMES = 80

const canvas = el('canvas', { tabIndex: 0 })
const search = el('input', { type: 'search' })
const count = el('small')
const watcher = new ResizeObserver(() => { fit(); wake() })

let nodes: Node[] = []
let links: [number, number][] = []
let signature = ''
let size = { width: 300, height: 300 }
let frame = 0
let steps = 0
let held: number | null = null
let hovered: number | null = null
let opening = 0

function rebuild() {
  const index = new Map(screen.notes.map((card, i) => [card.title.toLowerCase(), i]))
  const found = screen.notes.flatMap((card, i) =>
    card.links.map((link) => index.get(link)).filter((to) => to !== undefined && to !== i).map((to): [number, number] => [i, to!]))
  const next = JSON.stringify([screen.notes.map((card) => card.path), found])
  const old = new Map(nodes.map((node) => [node.path, node]))
  const colours = new Map(screen.folders.map((folder) => [folder.name, folderColour(folder.colour)]))
  const degrees = found.flat().reduce((sum, i) => sum.set(i, (sum.get(i) ?? 0) + 1), new Map<number, number>())
  nodes = screen.notes.map(({ path, title, glyph, folder }, i) => {
    const { x, y, vx, vy, isPinned } = old.get(path) ?? startOf(i, size)
    return { x, y, vx, vy, isPinned, path, title, glyph, colour: colours.get(folder) ?? null, degree: degrees.get(i) ?? 0 }
  })
  links = found
  if (next !== signature) { held = hovered = null; wake() } else paint()
  signature = next
}

function wake() {
  steps = 0
  if (!frame && canvas.isConnected) frame = requestAnimationFrame(tick)
}

function tick() {
  frame = 0
  const energy = step(nodes, links, size, held)
  steps++
  paint()
  if (held !== null || (energy >= REST_ENERGY && steps < MAX_STEPS)) frame = requestAnimationFrame(tick)
}

function fit() {
  const { width, height } = canvas.getBoundingClientRect()
  if (!width || !height) return
  size = { width, height }
  canvas.width = Math.round(width * devicePixelRatio)
  canvas.height = Math.round(height * devicePixelRatio)
}

const matches = () => {
  const text = search.value.trim().toLowerCase()
  return text ? new Set(nodes.flatMap((node, i) => (node.title.toLowerCase().includes(text) ? [i] : []))) : null
}

function paint() {
  const pen = canvas.getContext('2d')!
  const style = getComputedStyle(document.documentElement)
  const colour = (name: string) => style.getPropertyValue(`--${name}`)
  const found = matches()
  const near = hovered === null ? null
    : new Set([hovered, ...links.flatMap(([a, b]) => (a === hovered ? [b] : b === hovered ? [a] : []))])
  const isLit = (i: number) => (found ? found.has(i) : !near || near.has(i))
  count.textContent = found ? tr('{count} found', { count: found.size }) : `${nodes.length} · ${links.length}`
  pen.setTransform(devicePixelRatio, 0, 0, devicePixelRatio, 0, 0)
  pen.clearRect(0, 0, size.width, size.height)
  for (const [from, to] of links) {
    const isNear = hovered !== null && (from === hovered || to === hovered)
    pen.strokeStyle = colour(isNear ? 'accent' : 'border')
    pen.beginPath()
    pen.moveTo(nodes[from].x, nodes[from].y)
    pen.lineTo(nodes[to].x, nodes[to].y)
    pen.stroke()
  }
  pen.textAlign = 'center'
  pen.textBaseline = 'middle'
  nodes.forEach((node, i) => {
    const isCurrent = node.path === screen.tabs.current
    pen.globalAlpha = isLit(i) ? 1 : 0.2
    pen.fillStyle = isCurrent ? colour('accent') : node.colour ?? colour('muted')
    pen.beginPath()
    pen.arc(node.x, node.y, Math.min(5 + node.degree, 12), 0, Math.PI * 2)
    pen.fill()
    if (node.isPinned) { pen.strokeStyle = colour('ink'); pen.stroke() }
    if (node.glyph) { pen.font = '14px "Segoe UI Emoji"'; pen.fillText(node.glyph, node.x, node.y) }
    if (nodes.length <= MAX_NAMES || node.degree || isCurrent || (isLit(i) && (found || near))) {
      pen.font = '12px "Segoe UI"'
      pen.fillStyle = colour('ink')
      pen.fillText(node.title.length > 26 ? `${node.title.slice(0, 25)}…` : node.title, node.x, node.y + 20)
    }
  })
  pen.globalAlpha = 1
}

function hit(e: PointerEvent): number | null {
  const i = nodes.findLastIndex((node) => Math.hypot(node.x - e.offsetX, node.y - e.offsetY) <= HIT_RADIUS)
  return i < 0 ? null : i
}

function listen() {
  let from: { x: number; y: number } | null = null
  let pressed: number | null = null
  canvas.onpointerdown = (e) => {
    if (e.button !== 0) return
    pressed = hit(e)
    from = { x: e.offsetX, y: e.offsetY }
    canvas.setPointerCapture(e.pointerId)
  }
  canvas.onpointermove = (e) => {
    const isDragged = pressed !== null && from && (held !== null || Math.hypot(e.offsetX - from.x, e.offsetY - from.y) > 4)
    if (isDragged && nodes[pressed!]) {
      held = pressed
      Object.assign(nodes[held!], { x: e.offsetX, y: e.offsetY, vx: 0, vy: 0 })
      return wake()
    }
    const next = hit(e)
    if (next === hovered) return
    hovered = next
    canvas.style.cursor = next === null ? '' : 'pointer'
    paint()
  }
  canvas.onpointerup = () => {
    const clicked = held === null ? pressed : null
    pressed = held = null
    if (clicked === null || !nodes[clicked]) return wake()
    const { path } = nodes[clicked]
    if (opening) {
      clearTimeout(opening)
      opening = 0
      nodes[clicked].isPinned = !nodes[clicked].isPinned
      return wake()
    }
    opening = window.setTimeout(() => { opening = 0; select(path) }, DOUBLE_CLICK_MS)
  }
  canvas.onpointerleave = () => { if (held === null && hovered !== null) { hovered = null; paint() } }
}

export const graph: View = {
  name: 'graph',
  build(host) {
    search.placeholder = search.ariaLabel = tr('Find in graph')
    search.value = ''
    search.oninput = paint
    search.onkeydown = (e) => {
      const [first] = matches() ?? []
      if (e.key === 'Enter' && first !== undefined) select(nodes[first].path)
    }
    canvas.ariaLabel = tr('Graph')
    host.append(el('header', {}, el('h1', {}, tr('Graph')), search, count,
      el('small', {}, tr('Click opens a note, double click pins it in place'))), canvas)
    listen()
    fit()
    watcher.observe(canvas)
  },
  draw: rebuild,
  leave() {
    watcher.disconnect()
    cancelAnimationFrame(frame)
    clearTimeout(opening)
    frame = opening = 0
    held = hovered = null
  },
}
