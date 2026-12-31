// The layout of the link graph: notes push each other away, links pull. No
// step moves a note far, and none leaves the view.
export interface Body { x: number; y: number; vx: number; vy: number; isPinned: boolean }
export interface Size { width: number; height: number }

const REPULSION = 1600
const SPRING_LENGTH = 90
const SPRING = 0.02
const DAMPING = 0.85
const CENTRE_PULL = 0.008
/** Closer than this the push no longer grows. */
const MIN_DISTANCE = 14
const MAX_SPEED = 14
/** Room at the edges for a note and its name. */
const MARGIN = 28
const GOLDEN_ANGLE = 2.399963229728653

/** Where the note number `index` starts: on a spiral, never on a pile. */
export function startOf(index: number, { width, height }: Size): Body {
  const reach = Math.max(40, Math.min(width, height) / 2 - MARGIN)
  const radius = Math.min(reach, (reach / Math.sqrt(60)) * Math.sqrt(index + 1) * 1.6)
  const angle = index * GOLDEN_ANGLE
  return { x: width / 2 + Math.cos(angle) * radius, y: height / 2 + Math.sin(angle) * radius, vx: 0, vy: 0, isPinned: false }
}

/** Many notes in a narrow view need a harder pull, or they line up along its edges. */
function pullFor(count: number, extent: number): number {
  const reach = Math.max(20, extent / 2 - MARGIN)
  return Math.max(CENTRE_PULL, (count * REPULSION) / reach ** 3)
}

function push(body: Body, fx: number, fy: number, damping = 1) {
  const [vx, vy] = [(body.vx + fx) * damping, (body.vy + fy) * damping]
  const speed = Math.hypot(vx, vy)
  const scale = speed > MAX_SPEED ? MAX_SPEED / speed : 1
  body.vx = vx * scale
  body.vy = vy * scale
}

const inside = (place: number, extent: number) =>
  extent <= MARGIN * 2 ? extent / 2 : Math.min(Math.max(place, MARGIN), extent - MARGIN)

/** Moves everything one step, except pinned notes and the one `held`; gives how much moves, 0 when all is still. */
export function step(bodies: Body[], links: [number, number][], size: Size, held: number | null = null): number {
  const isFixed = (i: number) => bodies[i].isPinned || i === held
  const [pullX, pullY] = [pullFor(bodies.length, size.width), pullFor(bodies.length, size.height)]
  bodies.forEach((a, i) => {
    if (isFixed(i)) return
    let fx = (size.width / 2 - a.x) * pullX
    let fy = (size.height / 2 - a.y) * pullY
    bodies.forEach((b, j) => {
      if (i === j) return
      let [dx, dy] = [a.x - b.x, a.y - b.y]
      let distance = Math.hypot(dx, dy)
      if (distance < 0.5) {
        // On top of each other: part them along a fixed direction.
        [dx, dy, distance] = [Math.cos((i - j) * GOLDEN_ANGLE), Math.sin((i - j) * GOLDEN_ANGLE), 1]
      }
      const force = REPULSION / Math.max(distance, MIN_DISTANCE) ** 2 / distance
      fx += dx * force
      fy += dy * force
    })
    push(a, fx, fy, DAMPING)
  })
  for (const [from, to] of links) {
    const [a, b] = [bodies[from], bodies[to]]
    const [dx, dy] = [b.x - a.x, b.y - a.y]
    const distance = Math.max(Math.hypot(dx, dy), 0.01)
    const force = ((distance - SPRING_LENGTH) * SPRING) / distance
    if (!isFixed(from)) push(a, dx * force, dy * force)
    if (!isFixed(to)) push(b, -dx * force, -dy * force)
  }
  let energy = 0
  bodies.forEach((body, i) => {
    if (isFixed(i)) return
    const [x, y] = [inside(body.x + body.vx, size.width), inside(body.y + body.vy, size.height)]
    // Held by the edge, it no longer pushes against it.
    if (x !== body.x + body.vx) body.vx = 0
    if (y !== body.y + body.vy) body.vy = 0
    body.x = x
    body.y = y
    energy += body.vx ** 2 + body.vy ** 2
  })
  return energy
}
