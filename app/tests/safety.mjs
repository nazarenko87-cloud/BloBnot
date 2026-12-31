import fs from 'node:fs'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { launch, check, sleep, failures } from './cdp.mjs'
const [exe] = process.argv.slice(2)
const home = process.cwd() + '/home2'
fs.rmSync(home, { recursive: true, force: true }); fs.cpSync('vault', home + '/vault-copy', { recursive: true, preserveTimestamps: true })
const at = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(at(p), 'utf8'); const has = (p) => fs.existsSync(at(p))
const closeWindow = (pid) => execFileSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', fileURLToPath(new URL('close.ps1', import.meta.url)), String(pid)])
let a = await launch(exe, home, 9334)
const J = JSON.stringify
const card = (t) => `([...document.querySelectorAll('#cards button')].find(b=>b.querySelector('strong').textContent===${J(t)}))`
const byText = (sel, t) => `([...document.querySelectorAll(${J(sel)})].find(b=>b.textContent.startsWith(${J(t)})))`
const title = (t) => a.until(`document.querySelector('#title').value===${J(t)}`)
const menu = async (target, item) => { await a.click(target, 'right'); await a.until(`document.querySelector('.menu')`); await a.click(byText('.menu button', item)) }
const answer = async (text, button) => { await a.until(`document.querySelector('dialog.ask')`); if (text !== null) { await a.ev(`document.querySelector('dialog.ask input').select()`); await a.type(text) } await a.click(byText('dialog.ask button', button)); await a.until(`!document.querySelector('dialog')`) }
const write = async () => { if (await a.ev(`document.querySelector('#writing').hidden`)) await a.key('e', 'KeyE', 2); await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2) }
const ready = () => a.until(`document.querySelectorAll('#cards button').length>300`)
const toasts = () => a.ev(`document.querySelector('#toasts').textContent`)
const step = async (name, job) => { try { await job() } catch (e) { check(name + ': ' + e.message, false); await a.shot(`fail-${name}.png`); console.log('    ', await a.ev(`JSON.stringify([document.querySelector('#title').value, [...document.querySelectorAll('dialog, .menu')].map((d) => d.className + ': ' + d.textContent), document.querySelector('#toasts').textContent])`)); await a.key('Escape', 'Escape') } }
await ready()
await step('create', async () => {
  await a.click(byText('#folders button', 'Дом')); await a.key('n', 'KeyN', 2); await title('Новая заметка'); await sleep(200)
  await a.type('Моя новая'); await a.key('Enter', 'Enter'); await sleep(500)
  check('new note in the folder, named', has('Дом/Моя новая.md') && !has('Дом/Новая заметка.md'), J(has('Дом/Моя новая.md') && read('Дом/Моя новая.md')))
  await a.type('сразу текст'); await sleep(1200); check('typing goes into the note after Enter', read('Дом/Моя новая.md').includes('сразу текст'), J(read('Дом/Моя новая.md')))
})
await step('rename', async () => {
  await a.click(byText('#folders button', 'Все')); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('\\Заметка 5.md') || p === 'Заметка 5.md')
  await menu(card('Заметка 5'), 'Переименовать'); await answer('Пятая', 'Переименовать'); await a.until(`${card('Пятая')}`)
  check('renamed with links', has(f.replace('Заметка 5', 'Пятая')) && read('Дом/Проба.md').includes('[[Пятая]]'))
})
await step('pin and move', async () => {
  await menu(card('Заметка 9'), 'Закрепить'); await a.until(`document.querySelector('#cards').textContent.includes('📌')`); await sleep(200)
  check('pinned', JSON.parse(read('pinned.json')).includes('Заметка 9'))
  await menu(card('Смешанная'), 'Переместить'); await sleep(200); await a.click(byText('.menu button', 'Рецепты')); await sleep(400)
  check('moved, letter for letter', !has('Смешанная.md') && read('Рецепты/Смешанная.md') === '# Смешанная\r\n\r\nодна\nдве\r\nтри\n')
})
await step('delete and undo', async () => {
  await menu(card('CRLF'), 'Удалить'); await a.until(`document.querySelector('.toast button')`); check('in the trash', has('.trash/CRLF.md') && !has('CRLF.md'))
  await a.click(byText('.toast button', 'Вернуть')); await title('CRLF'); check('back again', read('CRLF.md') === '# CRLF\r\n\r\nпервая\r\nвторая\r\n')
})
await step('folders', async () => {
  await a.click('#folders h2 button'); await answer('Гараж', 'Создать'); await a.until(byText('#folders button', 'Гараж')); check('folder made', has('Гараж'))
  await menu(byText('#folders button', 'Гараж'), 'Переименовать'); await answer('Склад', 'Переименовать'); await a.until(byText('#folders button', 'Склад')); check('folder renamed', has('Склад') && !has('Гараж'))
  await menu(byText('#folders button', 'Склад'), 'Удалить'); await answer(null, 'Удалить папку'); await a.until(`!${byText('#folders button', 'Склад')}`); check('folder deleted', !has('Склад'))
})
await step('outside', async () => {
  await a.click(card('CRLF')); await title('CRLF'); await sleep(300); fs.writeFileSync(at('CRLF.md'), '# CRLF\r\n\r\nизвне\r\n'); await a.key('r', 'KeyR', 2)
  await a.until(`document.querySelector('#reading').textContent.includes('извне')`); check('outside change shown', true)
  await write(); await a.type('моё'); fs.writeFileSync(at('CRLF.md'), 'чужое'); await sleep(1500)
  const copies = fs.readdirSync(home + '/vault-copy').filter((f) => f.includes('conflict'))
  check('both texts kept', read('CRLF.md').endsWith('моё') && copies.length === 1 && read(copies[0]) === 'чужое', copies.join())
  check('told at once, and the copy is in the list', (await toasts()).includes('изменили и в другом месте') && await a.ev(`!!${card(copies[0]?.slice(0, -3))}`))
  await a.type(' и дальше'); await sleep(1300); check('the typing goes on', read('CRLF.md').endsWith('моё и дальше') && fs.readdirSync(home + '/vault-copy').filter((f) => f.includes('conflict')).length === 1)
})
await step('link', async () => {
  await a.click(card('Заметка 14')); await title('Заметка 14'); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 14.md'))
  await write(); await a.type(' см. ['); await sleep(100); check('one bracket opens nothing', await a.ev(`!document.querySelector('dialog')`))
  await a.type('['); await a.until(`document.querySelector('dialog.search')`); await a.type('Проба'); await a.until(`document.querySelector('#found strong')?.textContent==='Проба'`); await a.key('Enter', 'Enter'); await a.until(`!document.querySelector('dialog')`)
  await a.type(' и [['); await a.until(`document.querySelector('dialog.search')`); await a.key('Escape', 'Escape'); await a.until(`!document.querySelector('dialog')`); await a.type('сам]]'); for (let i = 0; i < 60 && !read(f).endsWith('сам]]'); i++) await sleep(50)
  check('[[ picks a note, Esc leaves the brackets', read(f).endsWith(' см. [[Проба]] и [[сам]]'), J(read(f).slice(-40)))
})
await step('caret', async () => {
  await a.click(card('Заметка 15')); await title('Заметка 15'); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 15.md'))
  let typed = ''; await write()
  for (let i = 0; i < 6; i++) {
    await a.key('p', 'KeyP', 2); await a.until(`document.querySelector('dialog.search')`); await a.key('Escape', 'Escape'); await a.until(`!document.querySelector('dialog')`)
    await a.type(`<${i}>`); typed += `<${i}>`; await sleep(30)
  }
  for (let i = 0; i < 60 && !read(f).endsWith(typed); i++) await sleep(50)
  check('typing goes on after a window closed by Esc', read(f).endsWith(typed), J(read(f).slice(-30)))
})
await step('no pause', async () => {
  await a.click(card('Заметка 16')); await title('Заметка 16'); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 16.md'))
  await write(); let i = 0
  for (; i < 30 && !read(f).includes('<0>'); i++) { await a.type(`<${i}>`); await sleep(250) }
  check('typing without a pause is saved too', i < 30, i)
  await a.key('k', 'KeyK', 2); await a.until(`document.querySelector('dialog.search')`); await a.type('Проба'); await a.until(`document.querySelector('#found strong')?.textContent==='Проба'`); await a.key('Enter', 'Enter'); await a.until(`!document.querySelector('dialog')`)
  for (let n = 0; n < 60 && !read(f).endsWith('[[Проба]]'); n++) await sleep(50)
  check('Ctrl+K puts a link in', read(f).endsWith('[[Проба]]'), J(read(f).slice(-30)))
})
await step('gone', async () => {
  await a.click(card('Заметка 11')); await title('Заметка 11'); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 11.md'))
  await write(); await a.type('спасено'); fs.rmSync(at(f)); await a.key('r', 'KeyR', 2); await sleep(1500)
  check('text of a removed note is not lost', has(f) && read(f).endsWith('спасено') && await a.ev(`document.querySelector('#title').value`) === 'Заметка 11')
})
await step('failed write', async () => {
  await a.click(card('Заметка 12')); await title('Заметка 12'); const f = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 12.md'))
  fs.chmodSync(at(f), 0o444); await write(); await a.type('трудное'); await a.until(`!document.querySelector('#unsaved').hidden`); await a.shot('07-unsaved.png')
  await a.click(card('Заметка 13')); await title('Заметка 13'); check('still told on another note', await a.ev(`!document.querySelector('#unsaved').hidden`))
  // A reminder on the screen must not swallow the question.
  await a.ev(`document.body.append(Object.assign(document.createElement('dialog'), { className: 'ask due' }))`)
  closeWindow(a.child.pid); await a.until(`document.querySelector('dialog.ask:not(.due)')`); await a.ev(`document.querySelector('.due').remove()`); check('asked before unsaved text is dropped', true); await a.shot('08-close.png'); await a.click(byText('dialog.ask button', 'Отмена')); await sleep(200)
  fs.chmodSync(at(f), 0o666); await a.until(`document.querySelector('#unsaved').hidden`); check('written once it can be', read(f).endsWith('трудное'))
  check('no false conflict', !fs.readdirSync(home + '/vault-copy', { recursive: true }).some((p) => p.includes('Заметка 12 (conflict')))
})
await step('keys', async () => {
  const n = await a.ev(`document.querySelectorAll('.tab').length`); const t = await a.ev(`document.querySelector('#title').value`)
  await a.key('Tab', 'Tab', 2); await sleep(300); check('Ctrl+Tab', await a.ev(`document.querySelector('#title').value`) !== t)
  await a.key('w', 'KeyW', 2); await sleep(300); check('Ctrl+W', await a.ev(`document.querySelectorAll('.tab').length`) === n - 1)
  const full = `window.__TAURI_INTERNALS__.invoke('plugin:window|is_fullscreen').then((is) => is === `
  await a.key('F11', 'F11'); await a.until(full + 'true)'); await a.key('F11', 'F11'); await a.until(full + 'false)'); check('F11 fills the screen and gives it back', true)
  await write(); await a.key('f', 'KeyF', 2); await sleep(200); check('find panel', await a.ev(`!!document.querySelector('.cm-search') && document.activeElement.name==='search'`)); await a.shot('09-find.png'); await a.key('Escape', 'Escape')
})
await step('password', async () => {
  await a.click(byText('.tools button', 'Настройки')); await a.click(byText('.settings-window nav button', 'Безопасность')); await a.click(byText('dialog button', 'Пароль')); await a.until(`document.querySelectorAll('dialog input').length===2`)
  await a.ev(`document.querySelectorAll('dialog input')[0].focus()`); await a.type('тест-1'); await a.ev(`document.querySelectorAll('dialog input')[1].focus()`); await a.type('тест-1'); await a.click(byText('dialog button', 'Сохранить')); await sleep(300)
  check('password set', (await toasts()).includes('Пароль задан')); await a.key('Escape', 'Escape')
})
await a.click(card('Заметка 20')); await title('Заметка 20'); await write(); await a.type('перед закрытием')
const tabs = await a.ev(`[...document.querySelectorAll('[role=tab]')].map(t=>t.textContent).join()`)
closeWindow(a.child.pid)
check('window closed', await Promise.race([a.exited.then(() => true), sleep(5000).then(() => false)]))
const f20 = fs.readdirSync(home + '/vault-copy', { recursive: true }).find((p) => p.endsWith('Заметка 20.md'))
check('last words saved on closing', read(f20).endsWith('перед закрытием')); console.log('logs', a.logs)
a = await launch(exe, home, 9334)
await step('restart', async () => {
  await a.until(`document.querySelector('#gate input')`); await a.shot('10-lock.png')
  check('nothing behind the lock', await a.ev(`document.querySelectorAll('#cards button').length===0`) && await a.ev(`window.__TAURI_INTERNALS__.invoke('open_vault').then(()=>false,()=>true)`))
  await a.type('не тот'); await a.key('Enter', 'Enter'); await a.until(`document.querySelector('#gate .error').textContent`); check('wrong password refused', await a.ev(`document.querySelector('#shell').hidden`))
  await a.type('тест-1'); await a.key('Enter', 'Enter'); await ready(); await title('Заметка 20')
  check('tabs are back', await a.ev(`[...document.querySelectorAll('[role=tab]')].map(t=>t.textContent).join()`) === tabs)
})
console.log('logs', a.logs)
closeWindow(a.child.pid); await Promise.race([a.exited, sleep(4000)])
process.exit(failures() ? 1 : 0)
