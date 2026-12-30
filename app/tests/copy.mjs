// The first copy and taking it again, from an invented vault that 2.x "opened last".
import fs from 'node:fs'
import { launch, check, sleep, failures } from './cdp.mjs'
const here = process.cwd(); const user = here + '/user'; const home = here + '/home5'
for (const d of [user, home]) fs.rmSync(d, { recursive: true, force: true })
for (const d of ['Local', 'Roaming']) fs.mkdirSync(user + '/AppData/' + d, { recursive: true })
fs.mkdirSync(user + '/.bloknot', { recursive: true }); fs.writeFileSync(user + '/.bloknot/settings.json', JSON.stringify({ vault: here + '/vault' }))
const a = await launch(process.argv[2], home, 9333, { USERPROFILE: user })
const read = (p) => fs.readFileSync(home + p, 'utf8')
const byText = (sel, t) => `([...document.querySelectorAll(${JSON.stringify(sel)})].find(b=>b.textContent.startsWith(${JSON.stringify(t)})))`
await a.until(`document.querySelector('#gate .accent')`)
check('the vault of 2.x is offered', (await a.ev(`document.querySelector('.path').textContent`)) === here + '/vault')
await a.click('#gate .accent'); await a.until(`document.querySelectorAll('#cards button').length>300`)
await a.key('e', 'KeyE', 2); await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); await a.type('в пробной')
const path = await a.ev(`document.querySelector('#cards [aria-current]').dataset.path`)
await a.click('.settings'); await a.click(byText('.menu button', 'Снять новую')); await a.until(`document.querySelector('dialog')`); await a.shot('13-again.png')
await a.click(byText('dialog button', 'Снять')); await a.until(`document.querySelector('#toasts').textContent.split('Скопировано').length===3`, 15000); await sleep(1500)
const source = fs.readFileSync('vault/' + path, 'utf8')
check('the new copy is as the vault', read('/vault-copy/' + path) === source && !(await a.ev(`document.querySelector('.cm-content').textContent`)).includes('в пробной'))
check('what was written is in the previous one', read('/vault-copy-previous/' + path) === source + 'в пробной')
check('no conflict notes', !fs.readdirSync(home + '/vault-copy').some((f) => f.includes('conflict')))
console.log('logs', a.logs); a.child.kill(); setTimeout(() => process.exit(failures()), 800)
