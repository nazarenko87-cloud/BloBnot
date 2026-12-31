// A board as one picture, to show to those who have no BloBnot.
import * as api from './api'
import type { Place } from './board'
import { svg } from './boardcards'
import { el } from './dom'

const MARGIN = 40
const SHARPNESS = 2
/** Longest side in pixels: a larger picture opens badly elsewhere. */
const LONGEST = 8000
const GRID = 24

const styles = () => [...document.styleSheets].flatMap((sheet) => [...sheet.cssRules]).map((rule) => rule.cssText).join('\n')

/** The drawing `layer`, which takes `place` on its board, as the bytes of a PNG file. */
export async function pictureOf(layer: HTMLElement, place: Place): Promise<Uint8Array> {
  const [width, height] = [place.width + 2 * MARGIN, place.height + 2 * MARGIN].map(Math.ceil)
  layer.style.transform = `translate(${MARGIN - place.x}px, ${MARGIN - place.y}px)`
  const sheet = el('div', { className: 'board' })
  Object.assign(sheet.style, { width: `${width}px`, height: `${height}px`, font: getComputedStyle(document.body).font, color: 'var(--ink)', backgroundSize: `${GRID}px ${GRID}px` })
  // A picture reaches no other files: those in the cards go into it.
  sheet.innerHTML = await api.withPictures(layer.outerHTML)
  sheet.prepend(el('style', {}, styles()))
  const page = svg('svg', { width, height, style: document.documentElement.style.cssText }, svg('foreignObject', { width, height }, sheet))
  const image = new Image()
  image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(new XMLSerializer().serializeToString(page))}`
  await image.decode()
  const scale = Math.min(SHARPNESS, LONGEST / Math.max(width, height))
  const canvas = el('canvas', { width: Math.round(width * scale), height: Math.round(height * scale) })
  canvas.getContext('2d')!.drawImage(image, 0, 0, canvas.width, canvas.height)
  const file = await new Promise<Blob | null>((done) => { canvas.toBlob(done) })
  if (!file) throw new Error('the picture was not drawn')
  return new Uint8Array(await file.arrayBuffer())
}
