// What stands beside the notes: tasks, table, graph, calculator, files, reminders, shelves, languages.
import fs from 'node:fs'
import { launch, check, sleep, failures } from './cdp.mjs'
const here = process.cwd(); const home = here + '/home3'; const down = home + '/down'
fs.rmSync(home, { recursive: true, force: true }); fs.cpSync('vault', home + '/vault-copy', { recursive: true, preserveTimestamps: true })
const at = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(at(p), 'utf8'); const has = (p) => fs.existsSync(at(p)); const json = (p) => JSON.parse(read(p))
const J = JSON.stringify; const picture = here + '/фото (1).png'
for (const d of [at('attachments'), at('_templates'), down]) fs.mkdirSync(d)
fs.copyFileSync(new URL('../public/assets/stickers/idea.png', import.meta.url), picture)
fs.writeFileSync(at('Лампа.md'), '---\nцена: 4,5\nстатус: в наличии\n---\n# Лампа\n\n#товар #свет\n\n**жирный** и [[Проба]] {{remind:2099-01-05T10:00}}\n\n> [!WARNING]\n> Осторожно, ток\n\n| a | b |\n|---|---|\n| 1 | **2** |\n')
fs.writeFileSync(at('Стол.md'), '---\nцена: 120\n---\n#товар к нему [[Лампа]]\n'); fs.writeFileSync(at('Письмо.md'), 'текст\r\nконец\r\n')
fs.writeFileSync(at('_templates/Отчёт.md'), '# Отчёт\n\nИтог:\n'); fs.writeFileSync(at('Тайная.md'), '---\nпин: 777\n---\nсекретноеслово\n')
const a = await launch(process.argv[2], home, 9336, { BLOBNOT_DOWNLOADS: down })
const byText = (sel, t) => `([...document.querySelectorAll(${J(sel)})].find(b=>b.textContent.startsWith(${J(t)})))`
const text = (sel) => a.ev(`document.querySelector(${J(sel)})?.textContent ?? ''`)
const card = (t) => `([...document.querySelectorAll('#cards button')].find(b=>b.querySelector('strong')?.textContent===${J(t)}))`
const go = async (t) => { if (await a.ev(`document.querySelector('#pane').hidden`)) await a.click(byText('#rail button', 'Заметки')); await a.click(card(t)); await a.until(`document.querySelector('#title').value===${J(t)} && !document.querySelector('#pane').hidden`); await sleep(150) }
const menu = async (target, item, button = 'right') => { await a.click(target, button); await a.until(`document.querySelector('.menu')`); await a.click(byText('.menu button', item)) }
const press = async (t) => { await a.click(byText('dialog button', t)) }
const saved = () => a.until(`document.querySelector('#status').textContent==='Сохранено'`)
const write = async () => { if (await a.ev(`document.querySelector('#writing').hidden`)) await a.key('e', 'KeyE', 2); await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2) }
const tool = (n) => a.click(`(document.querySelectorAll('#tools button')[${n}])`)
const toast = (t) => a.until(`document.querySelector('#toasts').textContent.includes(${J(t)})`, 20000)
/** Waits for what a file holds: the page shows it before it is on the disk. */
const onDisk = async (test) => { for (let i = 0; i < 60; i++) { try { if (test()) return true } catch { /* not there yet */ } await sleep(50) } return false }
const step = async (name, job) => { const t = performance.now(); try { await job() } catch (e) { check(name + ': ' + e.message, false); await a.shot(`fail-${name}.png`); for (let i = 0; i < 2; i++) await a.key('Escape', 'Escape') } console.log('     ' + name, Math.round(performance.now() - t), 'ms') }
const view = async (t) => { await a.click(byText('#rail button', t)); await a.until(`!document.querySelector('#view').hidden`) }
await a.unfold()
await step('tags', async () => { await a.click('#query'); await a.type('#товар'); await a.until(`document.querySelector('#count').textContent==='2'`); check('a tag lists its notes', true); await a.key('Escape', 'Escape'); await a.until(`document.querySelectorAll('#cards strong').length>300`) })
await step('tasks', async () => {
  await view('Горячие'); await a.type('Купить лампу'); await a.key('Enter', 'Enter'); await a.until(byText('.rows span', 'Купить'))
  await a.until(`document.querySelector('#view form input').value===''`); await a.type('Вторая'); await a.key('Enter', 'Enter'); await a.until(byText('.rows span', 'Вторая'))
  const file = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((f) => f.endsWith('.md') && fs.readFileSync(at(f), 'utf8').includes('Купить лампу'))
  check('tasks are in their file', !!file && /- \[ \] .*Купить лампу/.test(read(file)), file)
  await a.click(`(${byText('.rows span', 'Купить')}.parentElement.querySelector('input'))`); await a.until(`document.querySelector('.columns section+section').textContent.includes('Купить')`); check('done is marked', /- \[x\] Купить лампу/.test(read(file)))
  await a.click(`(${byText('.rows span', 'Вторая')}.parentElement.querySelector('button'))`); await a.until(`document.querySelector('dialog.ask')`); await a.type('Третья'); await press('Сохранить'); await a.until(byText('.rows span', 'Третья')); check('a task is edited', read(file).includes('Третья') && !read(file).includes('Вторая')); await a.shot('v1-tasks.png')
})
await step('table', async () => {
  await view('Таблица'); const cell = (row, n) => `([...document.querySelectorAll('.table tbody tr')].find(r=>r.cells[0].textContent===${J(row)}).cells[${n}].querySelector('button'))`
  check('a secret note shows no fields', !(await text('#view')).includes('777'))
  await a.click(byText('.table thead button', 'цена')); check('numbers sort by value', (await a.ev(`[...document.querySelectorAll('.table tbody tr')].map(r=>r.cells[0].textContent).slice(0,2).join()`)) === 'Лампа,Стол')
  await a.click(cell('Стол', 2)); await a.until(`document.activeElement.matches('.table input')`); await a.type('99'); await a.key('Enter', 'Enter'); check('a cell is written into the note', await onDisk(() => read('Стол.md') === '---\nцена: 99\n---\n#товар к нему [[Лампа]]\n'), J(read('Стол.md')))
  await a.until(`!document.querySelector('.table input') && ${cell('Стол', 2)}?.textContent==='99'`)
  await a.click(cell('Стол', 2)); await a.type('5'); await a.key('Escape', 'Escape'); await sleep(200); check('Esc leaves the cell', read('Стол.md').includes('цена: 99') && await a.ev(`!document.querySelector('.table input')`))
  await menu(cell('Лампа', 2), 'Показать только'); await sleep(200); check('filter by a value', await a.ev(`document.querySelectorAll('.table tbody tr').length`) === 1); await a.shot('v2-table.png'); await a.click('.chips button')
})
await step('graph', async () => { await view('Граф'); await a.ev(`document.querySelector('#view input').focus()`); await a.type('Лампа'); await sleep(300); await a.shot('v3-graph.png'); await a.key('Enter', 'Enter'); await a.until(`document.querySelector('#title').value==='Лампа' && document.querySelector('#view').hidden`); check('graph opens a note', true) })
await step('reading', async () => {
  check('callout', (await text('#reading .callout.warning strong')) === 'Внимание' && !(await text('#reading')).includes('[!'))
  check('links here', (await text('#foot')).includes('Ссылаются сюда (1)'))
  await a.ev(`navigator.clipboard.writeText=(t)=>{window.copied=t;return Promise.resolve()}`)
  await a.click('#reading table + button'); await a.click(byText('.menu button', 'Скопировать как')); check('table as Markdown', await a.ev('window.copied') === '| a | b |\n|---|---|\n| 1 | **2** |', J(await a.ev('window.copied')))
  await a.until(`!document.querySelector('.menu')`); await a.click('#reading table + button'); await a.click(byText('.menu button', 'Скопировать для')); await a.until(`!window.copied.startsWith('|')`); check('table for Excel', await a.ev('window.copied') === 'a\tb\n1\t2', J(await a.ev('window.copied')))
})
await step('writing', async () => {
  await write(); check('signs are hidden away from the caret', !(await text('.cm-content')).includes('**жирный') && (await text('.cm-content')).includes('жирный'))
  await go('Письмо'); await write(); await a.type('слово'); await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('Home', 'Home', 8); await tool(0); await tool(2); await a.key('End', 'End', 2); await tool(8); await a.click('.stickers button'); await saved()
  check('tools write Markdown', read('Письмо.md') === 'текст\r\nконец\r\n# **слово**![sticker](assets/stickers/done.png)', J(read('Письмо.md')))
  await tool(10); await a.type('ключ: 1'); await sleep(100); await saved(); await sleep(900); check('a field is added on top', read('Письмо.md').startsWith('---\r\nключ: 1\r\n---\r\nтекст\r\n'), J(read('Письмо.md').slice(0, 40)))
})
await step('calculator', async () => {
  await a.key('End', 'End', 2); await menu('#more', 'Калькулятор', 'left'); await a.until(`document.querySelector('.calculator')`)
  for (const [k, c] of [['1', 'Digit1'], ['2', 'Digit2'], ['*', 'Digit8'], ['3', 'Digit3'], ['Enter', 'Enter']]) await a.key(k, c)
  check('keys count', (await text('.calculator output')) === '36'); await a.shot('v4-calc.png'); await press('Вставить'); await sleep(1200); check('result in the note', read('Письмо.md').endsWith('.png)36'))
})
await step('files', async () => {
  await go('Стол'); await write()
  await a.ev(`(()=>{const c=document.createElement('canvas');c.width=c.height=9;return new Promise(r=>c.toBlob(b=>{const d=new DataTransfer();d.items.add(new File([b],'image.png',{type:'image/png'}));document.querySelector('.cm-content').dispatchEvent(new ClipboardEvent('paste',{clipboardData:d,bubbles:true,cancelable:true}));r()}))})()`)
  await a.until(`document.querySelector('#foot').textContent.includes('screenshot-')`); const shot = fs.readdirSync(at('attachments')).find((f) => f.startsWith('screenshot-'))
  check('a pasted picture is a file', !!shot && read('Стол.md').includes(`(attachments/${shot})`))
  await a.ev(`window.__TAURI_INTERNALS__.invoke('plugin:event|emit',{event:'tauri://drag-drop',payload:{paths:[${J(picture)},${J(here + '/none.pdf')}],position:{x:900,y:400}}})`)
  await toast('Не удалось прикрепить'); await a.until(`document.querySelector('#foot').textContent.includes('фото (1).png')`)
  check('a dropped file is taken in', has('attachments/фото (1).png') && fs.existsSync(picture) && !read('Стол.md').includes('none.pdf'))
  await a.key('e', 'KeyE', 2); await a.until(`[...document.querySelectorAll('#reading img')].length===2 && [...document.querySelectorAll('#reading img')].every(i=>i.naturalWidth>0)`); check('pictures are shown', true); await a.shot('v5-files.png')
  fs.writeFileSync(at('Стул.md'), `[x](attachments/${shot})`); await a.key('r', 'KeyR', 2); await a.until(byText('#cards strong', 'Стул'))
  await a.ev(`for (const d of document.querySelectorAll('#foot details')) d.open=true`); await sleep(100)
  await menu(byText('#foot button', 'screenshot'), 'Удалить', 'left'); await a.until(`document.querySelector('dialog.ask')`); await press('Удалить'); await toast('нужен другой'); check('a file needed elsewhere stays', has('attachments/' + shot) && !read('Стол.md').includes(shot))
  await menu(byText('#foot button', 'фото'), 'Удалить', 'left'); await a.until(`document.querySelector('dialog.ask')`); await press('Удалить'); await a.until(`!document.querySelector('#foot').textContent.includes('фото')`); await sleep(300); check('a file is deleted with its link', !has('attachments/фото (1).png') && !read('Стол.md').includes('%D1%84'), J(read('Стол.md')))
  check('no pictures without leave', (await a.ev(`fetch('http://attachment.localhost/..%5C..%5Cx.png').then(()=>1,()=>0)`)) === 0)
})
await step('exports', async () => {
  await go('Лампа'); await menu('#note-menu', 'Экспорт PDF'.replace('Экспорт PDF', 'Экспорт в PDF'), 'left'); await toast('Лампа.pdf'); check('PDF', fs.readFileSync(down + '/Лампа.pdf').subarray(0, 5).toString() === '%PDF-')
  await menu('#note-menu', 'Экспорт в HTML', 'left'); await toast('Лампа.html'); const page = fs.readFileSync(down + '/Лампа.html', 'utf8'); check('HTML', page.includes('<strong>жирный</strong>') && page.includes('<dt>цена</dt>') && page.includes('⏰ 2099-01-05 10:00') && page.split('<h1>').length === 2)
  await a.click('#settings'); await a.click(byText('.settings-window nav button', 'Хранение')); await press('Сделать копию'); await toast('Копия сохранена'); const zip = fs.readdirSync(down).filter((f) => f.endsWith('.zip')); check('backup', zip.length === 1 && !fs.readdirSync(down).some((f) => f.endsWith('.part')), zip[0])
})
await step('secret', async () => {
  await go('Тайная'); await a.click('#note-menu'); await a.until(`document.querySelector('.menu')`); check('no export of a hidden text', !(await text('.menu')).includes('PDF')); await a.key('Escape', 'Escape')
  await menu(card('Лампа'), 'Пометить'); await a.until(`${card('Лампа')}.textContent.includes('Секретная')`); check('marked secret', json('secret.json').includes('Лампа'))
})
await step('reminders', async () => {
  fs.writeFileSync(at('calendar_events.json'), '[]'); const soon = (m) => { const d = new Date(Date.now() + m * 60000); return new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16) }
  await menu(card('Стол'), 'Напомнить'); await a.until(`document.querySelector('dialog.ask')`); await a.ev(`document.querySelector('dialog input').value=${J(soon(-3))}`); await press('Сохранить')
  await a.until(`document.querySelector('.due')`, 25000); check('told when due', (await text('.due')).includes('Стол')); await a.shot('v6-due.png'); await press('1 час'); await a.until(`!document.querySelector('.due')`); await sleep(300)
  const when = new Date(json('reminders.json')['Стол']); check('put off by an hour', Math.abs(when - Date.now() - 3600e3) < 60e3, when)
  await view('Обзор')
  // A day that is drawn anew under the mouse does not take the click.
  for (let i = 0; i < 5 && !(await a.ev(`!!document.querySelector('.shelf')`)); i++) { await a.click(`(document.querySelector('.days [aria-current]'))`); await sleep(200) }
  await a.until(`document.querySelector('.shelf')`); await press('Добавить'); await a.until(`document.querySelector('dialog.ask')`); await a.ev(`document.querySelector('dialog.ask input').focus()`); await a.type('Врач'); await a.ev(`document.querySelectorAll('dialog.ask input')[1].value=${J(soon(200))}`); await press('Сохранить'); await sleep(600); check('an event of its own', JSON.stringify(fs.readdirSync(home + '/vault-copy').filter((f) => f.endsWith('.json')).map((f) => read(f))).includes('Врач')); await a.key('Escape', 'Escape'); await a.shot('v7-overview.png')
})
await step('shelves', async () => {
  await a.click(byText('#rail button', 'Заметки')); await menu(card('CRLF'), 'В архив'); await a.until(`!${card('CRLF')}`); check('archived', has('_archive/CRLF.md') && !has('CRLF.md'))
  await a.click('#archive'); await a.until(byText('.shelf li button', 'Вернуть')); await press('Вернуть'); await a.until(card('CRLF')); check('back from the archive', read('CRLF.md') === '# CRLF\r\n\r\nпервая\r\nвторая\r\n'); await a.key('Escape', 'Escape')
  await menu(card('CRLF'), 'Удалить'); await a.until(`!${card('CRLF')}`); await menu('#more', 'Корзина', 'left'); await a.until(byText('.shelf li button', 'Удалить')); await a.click(byText('.shelf li button', 'Удалить')); await a.until(`document.querySelector('dialog.ask')`); check('kept until the yes', has('.trash/CRLF.md')); await press('Удалить навсегда'); await a.until(`document.querySelector('.shelf .empty')`); check('deleted for good', !has('.trash/CRLF.md')); await a.key('Escape', 'Escape')
})
await step('template', async () => { await menu('#new-note', 'Отчёт', 'left'); await a.until(`document.querySelector('#title').value==='Новая заметка'`); await sleep(300); check('a note from a template', read('Новая заметка.md') === '# Новая заметка\n\nИтог:\n') })
await step('languages', async () => {
  await a.click('#settings'); const lang = async (l, t) => { await a.ev(`(()=>{const s=document.querySelector('.settings-window select');s.value='${l}';s.onchange()})()`); await a.until(`document.querySelector('.settings-window nav')?.textContent.startsWith(${J(t)})`) }
  await lang('uk', 'Зовнішній'); await a.shot('v8-uk.png'); check('Ukrainian', (await text('#rail')).includes('Швидкий пошук'), (await text('#rail')).slice(0, 60)); await lang('en', 'Appearance'); check('English', (await text('#rail')).startsWith('BHot tasks') && !/[а-яё]/i.test(await a.ev(`[...document.querySelectorAll('#rail button,#list>header button,#archive,.settings-window,#note-head button,#tools button')].map(e=>e.textContent+e.title).join()`).then((t) => t.replace(/Русский|Українська/g, ''))))
  check('the setting is with the notes', json('settings.json').language === 'en' && json('settings.json').editorScale === 1.1)
  await a.ev(`document.querySelectorAll('.settings-window nav button')[1].click()`); await a.ev(`(()=>{const s=document.querySelector('.settings-window select');s.value='1';s.onchange()})()`); await sleep(400); check('100 % is taken', json('settings.json').editorScale === 1)
})
check('no errors in the page', a.logs.filter((l) => !l.includes('attachment.localhost')).length === 0, a.logs.join('\n'))
a.child.kill(); setTimeout(() => process.exit(failures() ? 1 : 0), 500)
