import fs from 'node:fs'
import { launch, check, sleep, failures } from './cdp.mjs'
const [exe] = process.argv.slice(2)
const here = process.cwd(); const home = here + '/home'
fs.rmSync(home, { recursive: true, force: true })
const copy = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(copy(p), 'utf8')
const a = await launch(exe, home)
const card = (t) => `([...document.querySelectorAll('#cards button')].find(b=>b.querySelector('strong').textContent===${JSON.stringify(t)}))`
try {
  await a.until(`document.querySelector("#gate")?.hidden===false`)
  check('first start asks for a copy', (await a.ev(`document.querySelector('#gate').innerText`)).includes('копия базы'))
  await a.shot('01-gate.png')
  const n = await a.ev(`window.__TAURI_INTERNALS__.invoke('copy_vault',{from:${JSON.stringify(here + '/vault')}})`)
  check('copied', n === 306, n)
  await a.ev(`location.reload()`); await sleep(300)
  await a.until(`document.querySelectorAll('#cards button').length>300`)
  check('all listed', await a.ev(`document.querySelector('#scope-count').textContent`) === '306')
  check('pinned first', await a.ev(`document.querySelector('#cards strong').textContent`) === 'CRLF')
  check('secret hidden in list', !(await a.ev(`document.querySelector('#cards').textContent`)).includes('секретноеслово'))
  await a.shot('02-list.png')
  // reading
  await a.click(card('Проба')); await a.until(`document.querySelector('#title').value==='Проба'`)
  await a.until(`document.querySelector('#reading input')`); await a.shot('03-reading.png')
  check('fields hidden while reading', !(await a.ev(`document.querySelector('#reading').textContent`)).includes('status:'))
  await a.click('#reading input'); await sleep(1300)
  check('box ticked in the file', read('Дом/Проба.md').includes('- [x] купить краску') && read('Дом/Проба.md').startsWith('---\nstatus: open\n---'))
  await a.click(`(document.querySelectorAll('#reading input')[2])`); await sleep(1300)
  check('nested box', read('Дом/Проба.md').includes('  - [x] вложенный'))
  const before = fs.readFileSync(here + '/vault/Дом/Проба.md', 'utf8')
  check('real vault untouched', before.includes('- [ ] купить'))
  await a.click(`(document.querySelector('#reading [data-note="Заметка 5"]'))`); await a.until(`document.querySelector('#title').value==='Заметка 5'`)
  check('link opens a note, tabs', await a.ev(`document.querySelectorAll('.tab').length`) >= 2)
  // writing
  await a.key('e', 'KeyE', 2); await a.until(`!document.querySelector('#writing').hidden`)
  await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2)
  await a.type('напечатано'); check('status shows typing', await a.ev(`document.querySelector('#status').textContent`) === '…')
  await a.until(`document.querySelector('#status').textContent==='Сохранено'`)
  const f5 = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 5.md'))
  check('typed text saved', read(f5).endsWith('напечатано')); await a.shot('04-writing.png')
  // typed, then at once another note
  await a.type(' хвост'); await a.click(card('CRLF')); await a.until(`document.querySelector('#title').value==='CRLF'`)
  check('typed text saved on leaving', read(f5).endsWith('напечатано хвост'))
  for (const [t, p] of [['CRLF', 'CRLF.md'], ['Смешанная', 'Смешанная.md']]) {
    await a.click(card(t)); await a.until(`document.querySelector('#title').value===${JSON.stringify(t)}`)
    await sleep(400)
    if (await a.ev(`document.querySelector('#writing').hidden`)) await a.key('e', 'KeyE', 2)
    await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2)
    const was = read(p); await a.type('Ж'); await sleep(1300)
    check('line ends kept: ' + t, read(p) === was + 'Ж', JSON.stringify(read(p)))
  }
  // secret
  await a.click(card('Тайная')); await a.until(`document.querySelector('#title').value==='Тайная'`)
  check('secret veiled', !(await a.ev(`document.querySelector('#pane').textContent`)).includes('секретноеслово') && await a.ev(`!document.querySelector('#veil').hidden`))
  await a.click('#reveal'); await a.until(`document.querySelector('#reading').textContent.includes('секретноеслово')`)
  check('revealed on request', true)
  // danger
  await a.click(card('Опасная')); await a.until(`document.querySelector('#title').value==='Опасная'`); await sleep(300)
  check('no code from notes', await a.ev(`window.hacked===undefined && !document.querySelector('#reading img, #reading script')`))
  await a.shot('05-danger.png')
  // search
  await a.key('p', 'KeyP', 2); await a.until(`document.querySelector('dialog.search')`); await a.type('секретноеслово')
  await a.until(`document.querySelector('#found').textContent.includes('Тайная')`)
  check('search hides secret text', (await a.ev(`document.querySelector('#found').textContent`)).includes('Текст скрыт'))
  await a.key('Escape', 'Escape'); await sleep(100); check('Esc closes', !(await a.ev(`!!document.querySelector('dialog')`)))
  await a.key('p', 'KeyP', 2); await a.until(`document.querySelector('dialog.search')`); await a.type('вынести мусор')
  await a.until(`document.querySelector('#found mark')`); await a.shot('06-search.png')
  await a.key('Enter', 'Enter'); await a.until(`document.querySelector('#title').value==='Проба'`); await sleep(200)
  check('found place marked', await a.ev(`CSS.highlights.has('found')`))
  // long note
  const t = performance.now(); await a.click(card('Длинная')); await a.until(`document.querySelector('#title').value==='Длинная'`)
  console.log('     long note (reading), ms', Math.round(performance.now() - t))
} catch (e) { check('script ' + e.message, false); await a.shot('fail.png') }
console.log('logs', a.logs)
await a.ev(`window.__TAURI_INTERNALS__.invoke('plugin:window|destroy',{label:'main'})`).catch(() => {})
setTimeout(() => process.exit(failures() ? 1 : 0), 1500)
