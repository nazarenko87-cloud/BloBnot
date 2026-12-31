import assert from 'node:assert/strict'
import { test } from 'node:test'
import * as board from '../../src/board.ts'
import * as lines from '../../src/boardlines.ts'

const FILE = `{"nodes":[{"id":"a","type":"file","file":"Дом/А.md","x":0,"y":0,"width":200,"height":100,"foreign":1},
{"id":"b","type":"text","text":"мысль","x":400,"y":0,"width":200,"height":100},
{"id":"g","type":"group","label":"рамка","x":-50,"y":-50,"width":900,"height":300},{"id":"bad"}],
"edges":[{"id":"e","fromNode":"a","toNode":"b"}],"later":{"x":1}}`
const BOARD = board.parse(FILE)
const only = (...ids: string[]) => new Set(ids)

test('a board keeps what this program does not know', () => {
  assert.deepEqual(JSON.parse(board.serialize(BOARD)), JSON.parse(FILE))
  const changed = board.colour(board.move(BOARD, only('a'), 20, 0), only('a'), '3')
  assert.deepEqual(changed.nodes[0], { id: 'a', type: 'file', file: 'Дом/А.md', x: 20, y: 0, width: 200, height: 100, foreign: 1, color: '3' })
  assert.deepEqual([changed.nodes.slice(1), (changed as unknown as { later: object }).later], [BOARD.nodes.slice(1), { x: 1 }])
  assert.deepEqual(board.shownItems(BOARD).map((item) => item.id), ['a', 'b', 'g'])
})

test('what is no board is refused', () => {
  for (const text of ['', '{', 'null', '[]', '{}', '{"nodes":1}', '{"nodes":[],"edges":{}}']) assert.throws(() => board.parse(text), text)
  assert.deepEqual(board.parse('{"nodes":[]}'), board.EMPTY)
})

test('a new card has its middle where it was asked for', () => {
  const [next, id] = board.addItem(BOARD, { x: 503, y: 98 }, { type: 'text', text: 'x' })
  const item = board.itemOf(next, id)!
  assert.deepEqual([item.x, item.y, item.width, item.height, next.nodes.length], [390, 50, 220, 100, 5])
  assert.equal(BOARD.nodes.length, 4)
})

test('cards move in steps, and a small shake moves none', () => {
  assert.equal(board.move(BOARD, only('a'), 4, -4), BOARD)
  const { nodes } = board.move(BOARD, only('a', 'b'), 14, -26)
  assert.deepEqual(nodes.slice(0, 2).map(({ x, y }) => [x, y]), [[10, -30], [410, -30]])
  const small = board.itemOf(board.resize(BOARD, 'a', -500, 33), 'a')!
  assert.deepEqual([small.width, small.height], [100, 130])
})

test('an arrow goes with its card, but not the other way round', () => {
  assert.deepEqual(board.remove(BOARD, only('b')).edges, [])
  const without = board.remove(BOARD, only('e'))
  assert.deepEqual([without.nodes.length, without.edges], [4, []])
})

test('two cards have one arrow in each direction', () => {
  assert.equal(board.connect(BOARD, 'a', 'right', 'b', 'left'), BOARD)
  assert.equal(board.connect(BOARD, 'a', 'right', 'a', 'left'), BOARD)
  const both = board.connect(BOARD, 'b', 'left', 'a', 'right')
  const named = board.name(both, 'e', 'потом')
  assert.deepEqual(named.edges.map((edge) => [edge.fromNode, edge.toNode, edge.label]), [['a', 'b', 'потом'], ['b', 'a', undefined]])
  assert.deepEqual(board.name(named, 'e', '').edges[0], BOARD.edges[0])
})

test('undo and redo walk through the changes', () => {
  const moved = board.move(BOARD, only('a'), 50, 0)
  const cleared = board.remove(moved, only('a'))
  const history = board.did(board.did(board.begin(BOARD), moved), cleared)
  const back = board.undo(board.undo(board.undo(history)))
  assert.equal(back.now, BOARD)
  assert.equal(board.redo(back).now, moved)
  assert.equal(board.redo(board.redo(board.redo(back))).now, cleared)
  assert.deepEqual(board.did(back, cleared).future, [])
})

test('a text becomes a note under its first line', () => {
  assert.deepEqual(board.noteFrom('- [ ] **Купить** краску\n\nбелую\n'), { title: 'Купить краску', body: '# Купить краску\n\nбелую\n' })
  const long = 'слово '.repeat(30).trim()
  const { title, body } = board.noteFrom(long)
  assert.ok(title.length <= 80 && body.includes(long))
})

test('arrows leave from the sides that look at each other', () => {
  const at = (x: number, y: number) => ({ x, y, width: 200, height: 100 })
  assert.deepEqual(lines.facing(at(0, 0), at(400, 50)), ['right', 'left'])
  assert.deepEqual(lines.facing(at(400, 0), at(0, 0)), ['left', 'right'])
  assert.deepEqual(lines.facing(at(0, 0), at(150, 300)), ['bottom', 'top'])
  assert.deepEqual(lines.anchor(at(0, 0), 'right'), { x: 200, y: 50 })
  assert.equal(lines.nearestSide(at(0, 0), { x: 90, y: 95 }), 'bottom')
  const { path, label } = lines.curve({ x: 200, y: 50 }, 'right', { x: 400, y: 50 }, 'left')
  assert.deepEqual([path, label], ['M200 50C300 50 300 50 400 50', { x: 300, y: 50 }])
})

test('zooming holds the place under the mouse, fitting shows all', () => {
  const camera = { x: 100, y: 50, zoom: 1 }
  const at = { x: 300, y: 200 }
  assert.deepEqual(lines.toBoard(lines.zoomAt(camera, at, 2), at), lines.toBoard(camera, at))
  assert.equal(lines.zoomAt(camera, at, 1000).zoom, 3)
  const fitted = lines.fitTo(board.shownItems(BOARD), 980, 580)
  assert.deepEqual(fitted, { x: -90, y: -190, zoom: 1 })
  assert.equal(lines.fitTo([{ x: 0, y: 0, width: 1800, height: 100 }], 980, 580).zoom, 0.5)
})
