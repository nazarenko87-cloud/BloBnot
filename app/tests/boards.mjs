// Boards of cards: made, changed, taken back, kept safe from others, and never touching the notes.
import fs from 'node:fs'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { launch, check, sleep, failures } from './cdp.mjs'
const here = process.cwd(); const home = here + '/home6'
fs.rmSync(home, { recursive: true, force: true }); fs.cpSync('vault', home + '/vault-copy', { recursive: true, preserveTimestamps: true })
const at = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(at(p), 'utf8'); const board = (n = 'Планы') => JSON.parse(read(n + '.canvas'))
const J = JSON.stringify
fs.writeFileSync(at('Дом/Проба.md'), read('Дом/Проба.md').replace('# Проба\n', '# Проба\n\n#дом #ремонт\n').replace(/!\[.*\n/, '')); fs.writeFileSync(at('Тайная.md'), '# Тайная\n\n#скрыто\n\nсекретноеслово внутри\n')
const notes = () => Object.fromEntries(fs.readdirSync(at(''), { recursive: true }).filter((f) => f.endsWith('.md')).map((f) => [f, read(f)]))
const before = notes()
const FOREIGN = { nodes: [{ id: 'g', type: 'group', label: 'Рамка', x: -20, y: -20, width: 700, height: 400, background: 'x.png' }, { id: 's', type: 'file', file: 'Тайная.md', x: 0, y: 0, width: 240, height: 140 },
  { id: 'l', type: 'file', file: 'Нет такой.md', x: 300, y: 0, width: 240, height: 140 }, { id: 'w', type: 'link', url: 'https://example.com', x: 0, y: 200, width: 240, height: 60 },
  { id: 'h', type: 'text', text: '<img src=x onerror="window.hacked=1">**жир**', x: 300, y: 200, width: 240, height: 100, color: '"red;' }, { id: 'odd' }],
  edges: [{ id: 'e', fromNode: 's', toNode: 'l', fromEnd: 'arrow' }], more: { a: 1 } }
fs.writeFileSync(at('Чужая.canvas'), J(FOREIGN)); fs.writeFileSync(at('Сломанная.canvas'), '{ нет')
const down = here + '/down6'; fs.rmSync(down, { recursive: true, force: true }); fs.mkdirSync(down)
const a = await launch(process.argv[2], home, 9337, { BLOBNOT_DOWNLOADS: down })
const byText = (sel, t) => `([...document.querySelectorAll(${J(sel)})].find(b=>b.textContent.startsWith(${J(t)})))`
const text = (sel) => a.ev(`document.querySelector(${J(sel)})?.textContent ?? ''`)
const press = (t) => a.click(byText('dialog button', t))
const step = async (name, job) => { const t = performance.now(); try { await job() } catch (e) { check(name + ': ' + e.message, false); await a.shot(`fail-${name}.png`); for (let i = 0; i < 2; i++) await a.key('Escape', 'Escape') } console.log('     ' + name, Math.round(performance.now() - t), 'ms') }
const onDisk = async (test) => { for (let i = 0; i < 80; i++) { try { if (test()) return true } catch { /* not there yet */ } await sleep(50) } return false }
const toast = (t) => a.until(`document.querySelector('#toasts').textContent.includes(${J(t)})`)
const card = (t) => `([...document.querySelectorAll('.board .card')].find(b=>b.textContent.includes(${J(t)})))`
const middle = (e, dx = 0, dy = 0) => a.ev(`(()=>{const r=${e}.getBoundingClientRect();return [r.x+r.width/2+${dx},r.y+r.height/2+${dy}]})()`)
const mouse = (type, [x, y], more = {}) => a.send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1, ...more })
const drag = async (from, to) => { await mouse('mouseMoved', from, { button: 'none' }); await mouse('mousePressed', from); for (const k of [0.3, 0.7, 1]) await mouse('mouseMoved', [from[0] + (to[0] - from[0]) * k, from[1] + (to[1] - from[1]) * k], { buttons: 1 }); await mouse('mouseReleased', to) }
const twice = async (p) => { for (const n of [1, 2]) for (const t of ['mousePressed', 'mouseReleased']) await mouse(t, p, { clickCount: n }) }
const menu = async (e, item) => { await a.click(e, 'right'); await a.until(`document.querySelector('.menu')`); await a.click(byText('.menu button', item)); await sleep(80) }
const open = async (name) => { await a.ev(`(()=>{const s=document.querySelector('#view select');s.value=${J(name)};s.onchange()})()`); await sleep(300) }
const find = async (t) => { await a.until(`document.querySelector('dialog.search input')`); await a.type(t); await a.until(byText('#found li', t)); await a.key('Enter', 'Enter'); await a.until(`!document.querySelector('dialog.search')`) }
const node = (test) => board().nodes.find(test); const isText = (t) => (n) => n.text === t; const isNote = (f) => (n) => n.file === f
const view = async () => { await a.click(byText('#folders button', 'Доски')); await a.until(`document.querySelector('.board') && document.querySelector('#view select').options.length`) }
await a.until(`document.querySelectorAll('#cards button').length>300`)
await step('make', async () => {
  await view(); await a.click('#view .accent'); await a.until(`document.querySelector('dialog.ask')`); await press('Создать'); await a.until(`document.querySelector('#view select').value==='Планы'`)
  check('a board is a file', J(board()) === '{"nodes":[],"edges":[]}')
  await a.click(byText('.board-tools button', '+ Заметка')); await find('Проба'); await a.until(card('Проба'))
  const shown = await a.ev(`${card('Проба')}.textContent`); check('a card shows text and tags', shown.startsWith('ПробаТекст с') && shown.endsWith('#дом#ремонт'), shown.slice(0, 80))
  check('and is in the file', await onDisk(() => node(isNote('Дом/Проба.md'))))
  const [x, y] = await middle(card('Проба')); await twice([x + 330, y - 150]); await a.until(`document.activeElement.matches('.board textarea')`); await a.type('Купить краску\n\nбелую')
  check('what is typed is saved while typing', await onDisk(() => node(isText('Купить краску\n\nбелую'))) && await a.ev(`document.activeElement.matches('.board textarea')`))
  await a.key('Escape', 'Escape'); await a.until(`!document.querySelector('.board textarea')`)
  await twice([x + 330, y + 170]); await a.until(`document.querySelector('.board textarea')`)
  let i = 0; for (; i < 30 && !read('Планы.canvas').includes('<0>'); i++) { await a.type(`<${i}>`); await sleep(250) }
  check('typing without a pause is saved too', i < 30, i); await a.key('a', 'KeyA', 2); await a.key('Backspace', 'Backspace')
  await a.key('Escape', 'Escape'); await sleep(100); check('an empty text goes away', await a.ev(`document.querySelectorAll('.board .card').length`) === 2)
})
await step('change', async () => {
  const start = node(isNote('Дом/Проба.md')); const from = await middle(card('Проба')); await drag(from, [from[0] - 100, from[1] + 50])
  check('a card is moved', await onDisk(() => { const n = node(isNote('Дом/Проба.md')); return n.x === start.x - 100 && n.y === start.y + 50 }), J([start, node(isNote('Дом/Проба.md'))]))
  await mouse('mouseMoved', await middle(card('Проба')), { button: 'none' }); await drag(await middle(`${card('Проба')}.querySelector('.port.right')`), await middle(card('Купить'), -60))
  check('an arrow is drawn', await onDisk(() => { const [e] = board().edges; return e.fromNode === start.id && e.fromSide === 'right' && e.toSide === 'left' }), J(board().edges))
  await a.until(`document.querySelector('.layer [data-arrow]')`); const on = await a.ev(`(()=>{const p=document.querySelector('.layer .line');const q=p.getPointAtLength(p.getTotalLength()/2);const m=p.getScreenCTM();return [q.x*m.a+m.e,q.y*m.d+m.f]})()`)
  await twice(on); await a.until(`document.querySelector('dialog.ask')`); await a.type('потом'); await press('Сохранить'); check('an arrow has a label', await onDisk(() => board().edges[0].label === 'потом') && (await text('.layer text')) === 'потом')
  await a.click(card('Проба')); await drag(await middle(`${card('Проба')}.querySelector('.corner')`), await middle(`${card('Проба')}.querySelector('.corner')`, 60, 40))
  check('a card is resized', await onDisk(() => { const n = node(isNote('Дом/Проба.md')); return n.width === 300 && n.height === 180 }), J(node(isNote('Дом/Проба.md'))))
  await menu(card('Купить'), 'Цвет'); await a.click('.colours button:nth-child(4)'); check('a card is coloured', await onDisk(() => node((n) => n.type === 'text').color === '4')); await a.shot('b1-board.png')
})
await step('export', async () => {
  const more = async (item) => { await a.click('.board-tools .i-more'); await a.until(`document.querySelector('.menu')`); await a.click(byText('.menu button', item)); await toast('Сохранено') }
  await more('Экспорт в картинку'); const png = fs.readFileSync(down + '/Планы.png')
  // A plain sheet of this size would take some kilobytes.
  check('the board as a picture', png.toString('latin1', 1, 4) === 'PNG' && png.readUInt32BE(16) > 1000 && png.length > 20000, [png.readUInt32BE(16), png.readUInt32BE(20), png.length])
  await more('Сохранить файл доски'); check('the board as a file', await onDisk(() => J(JSON.parse(fs.readFileSync(down + '/Планы.canvas', 'utf8'))) === J(board())))
  await more('Экспорт в картинку'); check('never over another file', await onDisk(() => fs.existsSync(down + '/Планы (1).png')))
  // The messages lie over the cards.
  await a.until(`!document.querySelector('.toast')`)
})
await step('undo', async () => {
  const full = J(board()); await a.click(card('Проба')); await a.key('Delete', 'Delete'); await a.until(`!${card('Проба')}`)
  check('its arrow goes too', await onDisk(() => board().nodes.length === 1 && board().edges.length === 0)); check('the note stays', read('Дом/Проба.md') === before[Object.keys(before).find((f) => f.endsWith('Проба.md'))])
  await a.key('z', 'KeyZ', 2); check('Ctrl+Z brings both back', await onDisk(() => J(board()) === full)); await a.key('y', 'KeyY', 2); check('Ctrl+Y does it again', await onDisk(() => board().nodes.length === 1)); await sleep(50); await a.key('я', 'KeyZ', 2); check('undo on a Russian keyboard', await onDisk(() => J(board()) === full))
  await a.click(byText('#folders button', 'Таблица')); await a.until(`document.querySelector('#view input')`); await a.click('#view input'); await a.key('z', 'KeyZ', 2); await sleep(1200); check('elsewhere Ctrl+Z is not for the board', J(board()) === full); await view(); await a.until(card('Купить'))
})
await step('zoom', async () => {
  const p = await middle(card('Купить')); await a.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: p[0], y: p[1], deltaX: 0, deltaY: -200 }); await sleep(150)
  const q = await middle(card('Купить')); check('the wheel zooms under the mouse', Math.hypot(p[0] - q[0], p[1] - q[1]) < 2 && (await text('.zoom')) !== '100%', await text('.zoom'))
  await a.click(byText('#folders button', 'Граф')); await a.until(`!document.querySelector('.board')`); await view(); await sleep(300); const r = await middle(card('Купить')); check('the board is as it was left', Math.hypot(q[0] - r[0], q[1] - r[1]) < 1 && await a.ev(`!document.querySelector('.board-tools button[title*="Ctrl+Z"]').disabled`))
  await a.click('.zoom'); check('all is shown', (await text('.zoom')) === '100%')
})
await step('notes', async () => {
  await menu(card('Купить'), 'Превратить'); check('a text becomes a note', await onDisk(() => read('Купить краску.md') === '# Купить краску\n\nбелую\n' && node(isNote('Купить краску.md'))) && board().edges.length === 1)
  check('the board stays open', await a.ev(`!document.querySelector('#view').hidden && !!${card('белую')}`))
  await twice(await middle(card('Проба'))); await a.until(`document.querySelector('#title').value==='Проба' && document.querySelector('#view').hidden`); check('a double click opens the note', true)
  await a.ev(`(()=>{const t=document.querySelector('#title');t.value='Проба два';t.onchange()})()`); check('a renamed note stays on the board', await onDisk(() => node(isNote('Дом/Проба два.md')) && !fs.existsSync(at('Дом/Проба.md')))); await view(); await a.until(card('Проба два'))
})
await step('foreign', async () => {
  await open('Чужая'); await a.until(card('Тайная')); const shown = await text('.board'); check('a secret text is hidden', !shown.includes('секретноеслово') && !shown.includes('#скрыто') && shown.includes('Секретная'), shown.slice(0, 200))
  check('nothing in a card runs', await a.ev('window.hacked') === undefined || await a.ev('window.hacked') === null); check('a lost note is told', shown.includes('Заметка не найдена')); check('only looking changes nothing', read('Чужая.canvas') === J(FOREIGN)); await a.shot('b2-foreign.png')
  await menu(card('не найдена'), 'Выбрать'); await find('Смешанная'); await a.until(`!${card('не найдена')}`)
  const wanted = structuredClone(FOREIGN); wanted.nodes[2].file = 'Смешанная.md'; check('and bound again, the rest as it was', await onDisk(() => J(board('Чужая')) === J(wanted)), J(board('Чужая')))
  await open('Сломанная'); await toast('не удалось показать'); check('a broken file is left alone', read('Сломанная.canvas') === '{ нет')
})
await step('others', async () => {
  await open('Планы'); await a.until(card('Проба два')); const theirs = { ...board(), nodes: [...board().nodes, { id: 'n', type: 'text', text: 'из Obsidian', x: 0, y: 300, width: 200, height: 80 }] }
  fs.writeFileSync(at('Планы.canvas'), J(theirs)); await a.key('r', 'KeyR', 2); await a.until(card('из Obsidian')); check('a change from outside is shown', true)
  fs.writeFileSync(at('Планы.canvas'), J({ ...theirs, nodes: theirs.nodes.map((n) => (n.id === 'n' ? { ...n, text: 'их правка' } : n)) }))
  await menu(card('из Obsidian'), 'Убрать'); await toast('conflict'); const copy = fs.readdirSync(at('')).find((f) => f.startsWith('Планы (conflict'))
  check('two changes at once are both kept', !!copy && read(copy).includes('их правка') && !read('Планы.canvas').includes('Obsidian'), copy)
})
await step('board', async () => {
  const more = async (item) => { await a.click('.board-tools .i-more'); await a.until(`document.querySelector('.menu')`); await a.click(byText('.menu button', item)) }
  const was = read('Планы.canvas'); await more('Переименовать'); await a.until(`document.querySelector('dialog.ask')`); await a.ev(`document.querySelector('dialog.ask input').value='Дача'`); await press('Переименовать'); await a.until(`document.querySelector('#view select').value==='Дача'`); check('a board is renamed', read('Дача.canvas') === was && !fs.existsSync(at('Планы.canvas')))
  await more('Удалить'); await toast('.trash'); check('a deleted board is in the trash', read('.trash/Дача.canvas') === was && !fs.existsSync(at('Дача.canvas'))); await a.click(byText('.toast button', 'Вернуть')); await a.until(`document.querySelector('#view select').value==='Дача'`); check('and comes back', read('Дача.canvas') === was); await a.until(card('Проба два'))
})
await step('unsaved', async () => {
  const close = () => execFileSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', fileURLToPath(new URL('close.ps1', import.meta.url)), String(a.child.pid)])
  fs.chmodSync(at('Дача.canvas'), 0o444); const [x, y] = await middle('document.querySelector(".board")'); await twice([x, y - 230]); await a.until(`document.querySelector('.board textarea')`); await a.type('важное'); await a.until(`document.querySelector('#view header small').textContent.includes('Не сохран')`)
  close(); await a.until(`document.querySelector('dialog.ask')`); check('asked before an unsaved board is dropped', true); await a.shot('b3-close.png'); await press('Отмена'); await sleep(100); check('the text is still there', await a.ev(`[...document.querySelectorAll('.board textarea')].some(t=>t.value==='важное') || !!${card('важное')}`))
  fs.chmodSync(at('Дача.canvas'), 0o666); check('it is written once it can be', await onDisk(() => read('Дача.canvas').includes('важное')) || (await sleep(3000), read('Дача.canvas').includes('важное')))
  const now = notes(); const same = Object.keys(before).filter((f) => !f.endsWith('Проба.md')); check('no note was changed', same.every((f) => now[f] === before[f]) && Object.keys(now).length === Object.keys(before).length + 1)
  check('no errors in the page', a.logs.length === 0, a.logs.join('\n'))
  await a.until(`document.querySelector('.board')`); await twice([x - 300, y - 230]); await a.type('последнее'); await sleep(50); close(); await Promise.race([a.exited, sleep(5000)]); check('closing at once keeps the last text', read('Дача.canvas').includes('последнее'))
})
a.child.kill(); setTimeout(() => process.exit(failures() ? 1 : 0), 500)
