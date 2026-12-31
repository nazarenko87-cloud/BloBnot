import assert from 'node:assert/strict'
import { test } from 'node:test'
import type { Card } from '../../src/api.ts'
import { type Body, startOf, step } from '../../src/graphlayout.ts'
import * as marks from '../../src/marks.ts'
import { type Query, compareValues, fieldNames, rowsOf } from '../../src/tablequery.ts'

const card = (title: string, folder: string, modified: number, fields: Record<string, string>) =>
  ({ title, folder, modified, fields, path: `${folder}/${title}.md` }) as Card
const CARDS = [
  card('Report Oleg', 'Team', 1, { manager: 'Oleg', status: 'needs fixes', score: '3' }),
  card('Report Ira', 'Team', 2, { Manager: 'Ira', status: 'ok', score: '10' }),
  card('Lamp', 'Shop', 3, { price: '4,5' }),
  card('Plain', '', 4, {}),
]
const titles = (query: Partial<Query>) => rowsOf(CARDS, {
  text: '', folder: null, filters: new Map(), sort: { kind: 'modified' }, isAscending: false, onlyWithFields: true, ...query,
}).map((c) => c.title)

test('the table shows notes with fields, the last changed first', () => {
  assert.deepEqual(titles({}), ['Lamp', 'Report Ira', 'Report Oleg'])
  assert.equal(titles({ onlyWithFields: false })[0], 'Plain')
})

test('rows are filtered by text, folder and value, whatever the case', () => {
  assert.deepEqual(titles({ text: 'OLEG' }), ['Report Oleg'])
  assert.deepEqual(titles({ folder: 'Shop' }), ['Lamp'])
  assert.deepEqual(titles({ filters: new Map([['MANAGER', 'ira']]) }), ['Report Ira'])
})

test('a column sorts numbers by value and keeps empty cells last both ways', () => {
  const sort = { kind: 'field', name: 'Score' } as const
  assert.deepEqual(titles({ sort, isAscending: true }), ['Report Oleg', 'Report Ira', 'Lamp'])
  assert.deepEqual(titles({ sort }), ['Report Ira', 'Report Oleg', 'Lamp'])
  assert.deepEqual(['b', '10', '9', 'A', '2,5', '2026-01-02'].sort(compareValues), ['2,5', '9', '10', '2026-01-02', 'A', 'b'])
})

test('a field is one column whatever its case', () => assert.deepEqual(fieldNames(CARDS), ['manager', 'score', 'status', 'price']))

test('an attachment is named so that Markdown reads it back', () => {
  for (const name of ['фото (1).png', 'a[b].pdf', '100%.txt']) {
    assert.deepEqual(marks.attachmentsIn(`x ${marks.attachmentLink(name)} y`), [name])
  }
  assert.equal(marks.attachmentLink('a b.png'), '![a b.png](attachments/a%20b.png)')
  assert.equal(marks.attachmentLink('a.pdf'), '[📎 a.pdf](attachments/a.pdf)')
})

const applied = (body: string, changes: marks.Change[]) =>
  changes.toReversed().reduce((text, c) => text.slice(0, c.from) + c.insert + text.slice(c.to), body)

test('taking an attachment out leaves the rest of the text', () => {
  const body = 'a ![x](attachments/x.png) b\n![x](attachments/x.png)\n[y](attachments/y.pdf)\n![x](attachments/x.png)'
  assert.equal(applied(body, marks.withoutAttachment(body, 'x.png')), 'a  b\n[y](attachments/y.pdf)\n')
})

test('a new field goes among the others, or on top', () => {
  for (const [body, after] of [['text', '---\n\n---\ntext'], ['---\na: 1\n---\ntext', '---\na: 1\n\n---\ntext'], ['---\n---\n', '---\n\n---\n']]) {
    const change = marks.newField(body)
    const result = applied(body, [change])
    assert.equal(result, after)
    assert.equal(result.slice(change.caret - 1, change.caret + 1), '\n\n')
  }
})

test('a reminder is written as 2.x writes it', () =>
  assert.equal(marks.reminderMark(new Date(2026, 6, 3, 9, 5)), '{{remind:2026-07-03T09:05:00.000}}'))

test('table cells land in cells of their own', () =>
  assert.equal(marks.tsv([['a', ' b\nc '], ['1', '2\t3']]), 'a\tb c\n1\t2 3'))

const SIZE = { width: 600, height: 400 }
function settle(bodies: Body[], links: [number, number][] = [], held: number | null = null, size = SIZE) {
  let energy = 0
  for (let i = 0; i < 900; i++) energy = step(bodies, links, size, held)
  return energy
}

test('a pile of notes spreads out, comes to rest and stays in view', () => {
  const bodies = Array.from({ length: 60 }, () => ({ x: 300, y: 200, vx: 0, vy: 0, isPinned: false }))
  assert.ok(settle(bodies, [[0, 1], [1, 2]]) < 5)
  for (const [i, a] of bodies.entries()) {
    assert.ok(a.x >= 28 && a.x <= 572 && a.y >= 28 && a.y <= 372)
    for (const b of bodies.slice(i + 1)) assert.ok(Math.hypot(a.x - b.x, a.y - b.y) > 5)
  }
})

test('a pinned note and one being dragged stay where they are', () => {
  const bodies = [0, 1, 2].map((i) => startOf(i, SIZE))
  bodies[0].isPinned = true
  const places = bodies.map(({ x, y }) => [x, y])
  settle(bodies, [[0, 1], [1, 2]], 1)
  assert.deepEqual([0, 1].map((i) => [bodies[i].x, bodies[i].y]), places.slice(0, 2))
  assert.notDeepEqual([bodies[2].x, bodies[2].y], places[2])
})

test('a view too small for the margin keeps its middle', () => {
  const bodies = [startOf(0, { width: 40, height: 40 })]
  settle(bodies, [], null, { width: 40, height: 40 })
  assert.deepEqual([bodies[0].x, bodies[0].y], [20, 20])
})
