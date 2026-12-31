// Every text of the window is there in every language.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { coloursOf } from '../../src/styles.ts'
import { CATEGORIES } from '../../src/units.ts'

const root = path.join(import.meta.dirname, '../..')
const files = (dir: string, end: string) =>
  fs.readdirSync(path.join(root, dir), { recursive: true, encoding: 'utf8' }).filter((f) => f.endsWith(end))
    .map((f) => fs.readFileSync(path.join(root, dir, f), 'utf8'))
const tables: Record<string, Record<string, string>> = Object.fromEntries(['ru', 'uk'].map((lang) =>
  [lang, JSON.parse(fs.readFileSync(path.join(root, `src/strings/${lang}.json`), 'utf8'))]))

const literal = (text: string) => text.replace(/\\n/g, '\n').replace(/\\(.)/g, '$1')
function used(): Set<string> {
  const scripts = files('src', '.ts')
  const found = scripts.flatMap((text) => [...text.matchAll(/\b(?:tr|item|row|toggle|button|leaving|number|modeButton|move|edit|line|fill|name)\(((?:[^()']|'(?:[^'\\]|\\.)*')*)/g)]
    .flatMap(([call]) => [...call.matchAll(/'((?:[^'\\]|\\.)*)'/g)].map(([, text]) => literal(text))))
  const labels = scripts.flatMap((text) => [...text.matchAll(/(?:label|note|button): '([^']+)'/g)].map(([, label]) => label))
  const pages = ['index.html', 'phone.html'].map((name) => fs.readFileSync(path.join(root, name), 'utf8')).join('')
  const page = [...pages.matchAll(/data-(?:tr|tip)="([^"]+)"/g)].map(([, text]) => text)
  const problems = files('src-tauri/src', '.rs').flatMap((text) =>
    [...text.matchAll(/(?:Problem|Self)::new\("((?:[^"\\]|\\.)*)"\)/g)].map(([, text]) => literal(text)))
  const names = CATEGORIES.flatMap((c) => [c.name, c.note ?? c.name])
  // Of the arguments only English texts count, not signs, keys and class names.
  return new Set([...found.filter((text) => /^["{🔒↑]|^[A-Z][a-z]|^[a-z]+ [a-z]/u.test(text)), ...labels, ...page, ...problems, ...names])
}

const places = (text: string) => [...text.matchAll(/\{(\w+)\}/g)].map(([, name]) => name).sort().join()

for (const [lang, table] of Object.entries(tables)) {
  test(`${lang} has every text, with the same places to fill in`, () => {
    assert.deepEqual([...used()].filter((text) => !table[text]), [])
    assert.deepEqual(Object.entries(table).filter(([text, own]) => places(text) !== places(own)), [])
  })
}
test('both languages have the same texts', () =>
  assert.deepEqual(Object.keys(tables.ru).sort(), Object.keys(tables.uk).sort()))

function brightness(colour: string): number {
  const [r, g, b] = [1, 3, 5].map((at) => parseInt(colour.slice(at, at + 2), 16))
    .map((n) => (n / 255 <= 0.03928 ? n / 3294.6 : ((n / 255 + 0.055) / 1.055) ** 2.4))
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
function contrast(a: string, b: string): number {
  const [low, high] = [brightness(a), brightness(b)].sort((x, y) => x - y)
  return (high + 0.05) / (low + 0.05)
}

test('the texts can be read, light and dark', () => {
  for (const isDark of [false, true]) {
    const [, pane, , surface, accent, , , ink, muted, on] = coloursOf(isDark)
    // The hot tasks, as `style.css` has them.
    const hot = isDark ? '#ffb084' : '#963f0a'
    for (const [text, under] of [[ink, surface], [muted, surface], [accent, surface], [on, accent], [hot, surface], [hot, pane], ['#ffffff', '#b4531a']]) {
      assert.ok(contrast(text, under) >= 4.4, `${isDark}: ${text} on ${under} ${contrast(text, under).toFixed(2)}`)
    }
  }
})
