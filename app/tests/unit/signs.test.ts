// Every sign that the program names is drawn in icons.css.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import test from 'node:test'

const root = new URL('../../', import.meta.url)
const read = (name: string) => fs.readFileSync(new URL(name, root), 'utf8')

test('every sign has its drawing', () => {
  const code = [...fs.readdirSync(new URL('src', root)).filter((name) => name.endsWith('.ts')).map((name) => `src/${name}`), 'index.html', 'phone.html'].map(read).join('\n')
  const named = [/\b(?:iconButton|sign)\('([a-z]+)'/g, /\bsign: '([a-z]+)'/g, /\b(?:edit|line)\('([a-z]+)', '[A-Z]/g, /[ "'`]i-([a-z]+)/g]
    .flatMap((pattern) => [...code.matchAll(pattern)].map(([, name]) => name))
  const drawn = new Set([...read('src/icons.css').matchAll(/^\.i-([a-z]+) \{/gm)].map(([, name]) => name))
  assert.ok(named.length > 40)
  assert.deepEqual([...new Set(named)].filter((name) => !drawn.has(name)), [])
  assert.deepEqual([...drawn].filter((name) => !named.includes(name) && !['up', 'down'].includes(name)), [])
})
