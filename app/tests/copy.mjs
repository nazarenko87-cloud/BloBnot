// The first copy, its attachments and taking it again, from an invented vault that 2.x "opened last".
import fs from 'node:fs'
import { launch, check, sleep, failures } from './cdp.mjs'
const here = process.cwd(); const user = here + '/user'; const home = here + '/home5'
for (const d of [user, home]) fs.rmSync(d, { recursive: true, force: true })
fs.rmSync(here + '/vault5', { recursive: true, force: true }); fs.cpSync('vault', 'vault5', { recursive: true, preserveTimestamps: true }); fs.mkdirSync('vault5/attachments'); fs.writeFileSync('vault5/attachments/a.txt', 'вложение')
for (const d of ['Local', 'Roaming']) fs.mkdirSync(user + '/AppData/' + d, { recursive: true })
fs.mkdirSync(user + '/.bloknot', { recursive: true }); fs.writeFileSync(user + '/.bloknot/settings.json', JSON.stringify({ vault: here + '/vault5' }))
const a = await launch(process.argv[2], home, 9335, { USERPROFILE: user })
process.on('uncaughtException', async (e) => { console.log('FAIL', e.message); await a.shot('fail-copy.png'); console.log(await a.ev(`document.querySelector('#toasts').innerText`)); process.exit(1) })
const read = (p) => fs.readFileSync(home + p, 'utf8')
const byText = (sel, t) => `([...document.querySelectorAll(${JSON.stringify(sel)})].find(b=>b.textContent.startsWith(${JSON.stringify(t)})))`
await a.until(`document.querySelector('#gate .accent')`)
check('the vault of 2.x is offered', (await a.ev(`document.querySelector('.path').textContent`)) === here + '/vault5')
await a.click('#gate .accent'); await a.until(`document.querySelectorAll('#cards button').length>300`)
check('attachments are copied too', read('/vault-copy/attachments/a.txt') === 'вложение')
fs.rmSync(home + '/vault-copy/attachments', { recursive: true }); await a.ev('location.reload()'); await a.until(byText('.toast button', 'Скопировать вложения')); await a.click(byText('.toast button', 'Скопировать вложения')); await a.until(`document.querySelector('#toasts').textContent.includes('Скопировано вложений: 1')`)
check('missing attachments are offered', read('/vault-copy/attachments/a.txt') === 'вложение')
await a.key('e', 'KeyE', 2); await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); await a.type('в пробной')
const path = await a.ev(`document.querySelector('#cards [aria-current]').dataset.path`)
await a.click(byText('.tools button', 'Настройки')); await a.click(byText('.settings-window nav button', 'Хранение')); await a.click(byText('dialog button', 'Снять новую')); await a.until(`document.querySelector('dialog.ask')`); await a.shot('13-again.png')
await a.click(byText('dialog.ask button', 'Снять')); await a.until(`/Скопировано: [^0-9]*30/.test(document.querySelector('#toasts').textContent)`, 15000); await sleep(1500)
const source = fs.readFileSync('vault5/' + path, 'utf8')
check('the new copy is as the vault', read('/vault-copy/' + path) === source && !(await a.ev(`document.querySelector('.cm-content').textContent`)).includes('в пробной'))
check('what was written is in the previous one', read('/vault-copy-previous/' + path) === source + 'в пробной')
check('no conflict notes', !fs.readdirSync(home + '/vault-copy').some((f) => f.includes('conflict')))
console.log('logs', a.logs); a.child.kill(); setTimeout(() => process.exit(failures()), 800)
