// The window itself: its menu, the list with folders, the head and the foot of a note.
import fs from 'node:fs'
import { BARE, launch, check, sleep, failures } from './cdp.mjs'
const here = process.cwd(); const home = here + '/home7'; const J = JSON.stringify
for (const dir of [home, home + '-webview']) fs.rmSync(dir, { recursive: true, force: true }); fs.cpSync('vault', home + '/vault-copy', { recursive: true, preserveTimestamps: true })
const at = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(at(p), 'utf8')
fs.writeFileSync(at('Дом/Метки.md'), '# Метки\n\n#дача #забор\n'); fs.writeFileSync(at('Ещё метка.md'), '#дача\n')
const a = await launch(process.argv[2], home, 9338)
const byText = (sel, t) => `([...document.querySelectorAll(${J(sel)})].find(b=>b.textContent.startsWith(${J(t)})))`
const card = (t) => `([...document.querySelectorAll('#cards button')].find(b=>b.querySelector('strong')?.textContent===${J(t)}))`
const text = (sel) => a.ev(`document.querySelector(${J(sel)})?.textContent ?? ''`)
const seen = (sel) => a.ev(`!!document.querySelector(${J(sel)})?.checkVisibility()`)
const title = (t) => a.until(`document.querySelector('#title').value===${J(t)}`)
const folded = (name) => a.ev(`document.querySelector('.group[data-folder="${name}"]').ariaExpanded==='false'`)
const count = (n) => a.until(`document.querySelector('#count').textContent===${J(String(n))}`)
const onDisk = async (test) => { for (let i = 0; i < 80; i++) { if (test()) return true; await sleep(50) } return false }
const step = async (name, job) => { try { await job() } catch (e) { check(name + ': ' + e.message, false); await a.shot(`fail-${name}.png`); for (let i = 0; i < 2; i++) await a.key('Escape', 'Escape') } }
await a.until(`document.querySelector('.group')`)
await step('folders', async () => {
  check('folders are folded at first', await folded('Дом') && !(await a.ev(`!!${card('Метки')}`)))
  await a.click(byText('.group', 'Дом')); await a.until(card('Метки')); check('one is opened', !(await folded('Дом')) && await folded('Работа'))
  await a.ev('location.reload()'); await sleep(300); await a.until(card('Метки')); check('it stays open', !(await folded('Дом')) && await folded('Работа'))
  await a.click(byText('.group', 'Дом')); await a.until(`!${card('Метки')}`)
})
await step('search in the list', async () => {
  await a.click('#query'); await a.type('вынести мусор'); await count(1); check('found in a folded folder', await a.ev(`!!${card('Проба')}`) && await a.ev(`document.querySelectorAll('.group').length`) === 1)
  await a.type('ъъъ'); await count(0); check('told when nothing is found', (await text('#cards')) === 'Ничего не найдено')
  await a.click('#clear-query'); await count(308); check('cleared, folded again', await folded('Дом') && await a.ev(`document.activeElement.id`) === 'query')
  await a.click('#query'); await a.type('вынести мусор'); await count(1); await a.key('n', 'KeyN', 2); await title('Новая заметка'); await a.until(card('Новая заметка')); check('a new note is seen in the list', (await a.ev(`document.querySelector('#query').value`)) === '' && fs.existsSync(at('Новая заметка.md')))
})
await step('tags', async () => {
  await a.click('#query'); await a.type('Метки'); await a.until(card('Метки')); await a.click(card('Метки')); await title('Метки'); await a.key('Escape', 'Escape')
  check('the place of the note', (await text('#folder')).startsWith('Дом'))
  await a.click(byText('.facts button', '#дача')); await count(2); check('a tag of the note lists its notes', await a.ev(`!!${card('Ещё метка')}`)); await a.click('#clear-query')
  await a.click(byText('.facts button', '+')); await a.type('сад'); check('a tag is added', await onDisk(() => read('Дом/Метки.md') === '# Метки\n\n#дача #забор\n#сад'), J(read('Дом/Метки.md')))
  await a.until(byText('.facts button', '#сад'))
})
await step('sides', async () => {
  await a.click('#mode [data-mode=split]'); check('text and preview side by side', await seen('#writing') && await seen('#reading'))
  await a.key('End', 'End', 2); await a.type(' **живо**'); await a.until(`document.querySelector('#reading strong')?.textContent==='живо'`); check('the preview follows the typing', true); await a.shot('l1-split.png')
  await a.click('#mode [data-mode=read]'); check('only reading', !(await seen('#writing')) && await seen('#reading'))
  await a.key('e', 'KeyE', 2); check('only writing', await seen('#writing') && !(await seen('#reading')))
})
await step('head', async () => {
  await a.click('#pin'); await a.until(`document.querySelector('#pin.on')`); check('pinned from the head', JSON.parse(read('pinned.json')).includes('Метки') && await a.ev(`!!${card('Метки')}`))
  await a.click('#pin'); await a.until(`!document.querySelector('#pin.on')`)
  await a.ev(`navigator.clipboard.writeText=(t)=>{window.copied=t;return Promise.resolve()}`); await a.click('#copy-path'); await a.until('window.copied'); check('the path is copied', fs.existsSync(await a.ev('window.copied')) && (await a.ev('window.copied')).endsWith('Метки.md'), await a.ev('window.copied'))
  await a.click('#remind'); await a.click(byText('.menu button', 'Напоминание к заметке')); await a.until(`document.querySelector('dialog.ask')`); await a.click(byText('dialog button', 'Сохранить')); await a.until(`document.querySelector('#remind.on')`)
  await a.click('#remind'); await a.click(byText('.menu button', 'Убрать')); await a.until(`!document.querySelector('#remind.on')`); check('a reminder is set and removed', true)
})
await step('menu', async () => {
  await a.key('.', 'Period', 2); check('only the note', !(await seen('#rail')) && !(await seen('#list')) && await seen('#pane')); await a.shot('l2-focus.png')
  await a.key('Escape', 'Escape'); check('Esc brings the rest back', await seen('#rail') && await seen('#list'))
  await a.click(byText('#rail button', 'Заметки')); check('the list goes', !(await seen('#list'))); await a.click(byText('#rail button', 'Обзор')); await a.until(`!document.querySelector('#view').hidden`); await a.click(byText('#rail button', 'Заметки')); check('and stays away', !(await seen('#list')) && await seen('#pane')); await a.click(byText('#rail button', 'Заметки')); check('and comes', await seen('#list'))
  await a.click('#rail header button'); check('the menu without names', await a.ev(`document.querySelector('#rail').offsetWidth`) < 70 && !(await seen('#more span'))); check('every sign is drawn', await a.ev(BARE) === '', await a.ev(BARE)); await a.click('#rail header button')
})
await step('recent', async () => {
  await a.click('#query'); await a.type('CRLF'); await count(1); await a.click(card('CRLF')); await title('CRLF'); await a.key('w', 'KeyW', 2); await a.until(`document.querySelector('#title').value!=='CRLF'`); await a.click('#clear-query')
  await a.click('#recent'); await a.click(byText('.recent button', 'CRLF')); await title('CRLF'); check('a closed note is among the recent ones', true); await a.click('#recent').catch(() => {})
})
await step('sheet', async () => {
  const sheet = `[...document.querySelectorAll('.unfolded')].sort((a,b)=>b.offsetHeight-a.offsetHeight)[0]`
  await a.ev(`document.querySelectorAll('.group[aria-expanded=false]').forEach((b)=>document.querySelector('[data-folder="'+b.dataset.folder+'"]').click())`); await a.until(`!!document.querySelector('.unfolded')`)
  const edge = (sel) => a.ev(`Math.round((${sheet}).querySelector('${sel}').getBoundingClientRect().left)`)
  check('the notes begin under the name of their folder', Math.abs(await edge('li strong') - await edge('.group > span')) <= 2, `${await edge('li strong')} ${await edge('.group > span')}`); await a.shot('l4-sheet.png')
  await a.ev(`document.querySelector('#cards').scrollTop=(${sheet}).offsetTop-document.querySelector('#cards').offsetTop+300`); await sleep(150)
  check('the name of the folder stays in sight', await a.ev(`Math.abs((${sheet}).querySelector('.folder').getBoundingClientRect().top-document.querySelector('#cards').getBoundingClientRect().top)<=2`)); await a.shot('l5-sheet.png')
  check('a note scrolled to is not under that name', await a.ev(`(()=>{const b=(${sheet}).querySelectorAll('li button[data-path]')[2];b.scrollIntoView({block:'nearest'});const r=b.getBoundingClientRect();return b.contains(document.elementFromPoint(r.x+40,r.y+4))})()`))
})
await step('about', async () => {
  const { version } = JSON.parse(fs.readFileSync(new URL('../src-tauri/tauri.conf.json', import.meta.url), 'utf8'))
  await a.click('#settings'); await a.click(byText('.settings-window nav button', 'О программе')); await a.until(`document.querySelector('.tab-body').textContent.includes('v${version}')`).catch(() => {})
  const about = await a.ev(`document.querySelector('.tab-body').innerText`); check('the version is told', about.includes('v' + version), about)
  check('the address on GitHub', await a.ev(`document.querySelector('.tab-body a')?.href`) === 'https://github.com/nazarenko87-cloud/BloBnot'); await a.shot('l3-about.png')
  await a.click(byText('dialog button', 'Закрыть'))
})
check('no errors in the page', a.logs.length === 0, a.logs.join('\n'))
process.exit(failures() ? 1 : 0)
