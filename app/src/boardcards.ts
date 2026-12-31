// How a card and an arrow of a board look.
import type { Card } from './api'
import { type Arrow, type Item, isNote } from './board'
import { type Side, SIDES, anchor, curve, facing } from './boardlines'
import { el } from './dom'
import { tr } from './i18n'
import { html } from './reading'
import { secretText } from './signs'

/** The colours a `.canvas` file calls "1" to "6". */
export const TONES = ['#e5484d', '#e9973f', '#d9b91c', '#3fae62', '#2fb3b8', '#9b72ee']
const MAX_TAGS = 4

/** Another program may have put any colour there; what is none is not used. */
const toneOf = (color: string | undefined) =>
  TONES[Number(color) - 1] ?? (/^#[\da-f]{6}$/i.test(color ?? '') ? color! : null)

export function svg<K extends keyof SVGElementTagNameMap>(tag: K, attributes: Record<string, string | number>, ...children: Node[]) {
  const element = document.createElementNS('http://www.w3.org/2000/svg', tag)
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, String(value))
  element.append(...children)
  return element
}

export function place(element: HTMLElement, { x, y, width, height }: Item) {
  Object.assign(element.style, { left: `${x}px`, top: `${y}px`, width: `${width}px`, height: `${height}px` })
}

/** What stands on a card; gives its name for those who cannot see it. */
function fill(item: Item, note: Card | undefined): [name: string, ...content: Node[]] {
  if (item.type === 'text') {
    const text = el('div', { className: 'prose' })
    text.innerHTML = html(item.text ?? '')
    return [item.text ?? '', text]
  }
  const file = item.file ?? item.url ?? item.label ?? ''
  if (!isNote(item)) return [file, el('strong', {}, file)]
  const title = file.replace(/^.*\//, '').replace(/\.md$/i, '')
  if (!note) return [title, el('strong', {}, title), el('p', { className: 'lost' }, tr('Note not found'))]
  const tags = note.isSecret ? [] : note.tags.slice(0, MAX_TAGS)
  // Lines of nothing but tags would say the same twice.
  const text = note.text.replace(/^(\s*#[^\s#]+)+\s*$\n?/gm, '')
  return [note.title, el('strong', {}, note.glyph ? `${note.glyph} ${note.title}` : note.title),
    el('p', {}, ...(note.isSecret ? secretText() : [text])),
    ...(tags.length ? [el('footer', {}, ...tags.map((tag) => el('span', {}, `#${tag}`)))] : [])]
}

export function cardElement(item: Item, note: Card | undefined, isChosen: boolean): HTMLElement {
  const isFrame = item.type === 'group'
  const [name, ...content] = fill(item, note)
  const handles = isFrame ? [] : [...SIDES.map((side) => {
    const port = el('i', { className: `port ${side}`, title: tr('Drag to another card to connect them') })
    port.dataset.side = side
    return port
  }), el('i', { className: 'corner', title: tr('Size') })]
  const card = el('div', { className: `card ${isFrame ? 'frame' : ''} ${isChosen ? 'chosen' : ''}`, tabIndex: isFrame ? -1 : 0, ariaLabel: name },
    el('div', { className: 'inside' }, ...content), ...handles)
  card.dataset.id = item.id
  const tone = toneOf(item.color)
  if (tone) { card.classList.add('toned'); card.style.setProperty('--tone', tone) }
  place(card, item)
  return card
}

export function arrowElement(arrow: Arrow, from: Item, to: Item, isChosen: boolean): SVGGElement {
  const [out, into] = facing(from, to)
  const known = (side: Side | undefined, other: Side) => (side && SIDES.includes(side) ? side : other)
  const [fromSide, toSide] = [known(arrow.fromSide, out), known(arrow.toSide, into)]
  const { path, label } = curve(anchor(from, fromSide), fromSide, anchor(to, toSide), toSide)
  const group = svg('g', { 'data-arrow': arrow.id, class: isChosen ? 'chosen' : '' },
    svg('path', { d: path, class: 'hit' }), svg('path', { d: path, class: 'line', 'marker-end': 'url(#arrowhead)' }))
  const tone = toneOf(arrow.color)
  if (tone) group.style.setProperty('--tone', tone)
  if (arrow.label) {
    const text = svg('text', { x: label.x, y: label.y })
    text.textContent = arrow.label
    group.append(text)
  }
  return group
}

export const arrowhead = () => svg('defs', {}, svg('marker', {
  id: 'arrowhead', viewBox: '0 0 10 10', refX: 9, refY: 5, markerWidth: 7, markerHeight: 7, orient: 'auto-start-reverse',
}, svg('path', { d: 'M0 0L10 5L0 10z', fill: 'context-stroke' })))
