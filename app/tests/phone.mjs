// The pages of the phone, in the window of the PC at the size of a phone. What
// only Android can do is played: picking a folder, printing, its back button.
import fs from 'node:fs'
import { BARE, launch, check, sleep, failures } from './cdp.mjs'
const [exe] = process.argv.slice(2)
const here = process.cwd(); const home = here + '/home-phone'
for (const dir of [home, home + '-webview']) fs.rmSync(dir, { recursive: true, force: true })
fs.cpSync('vault', home + '/vault-copy', { recursive: true, preserveTimestamps: true })
const copy = (p) => home + '/vault-copy/' + p; const read = (p) => fs.readFileSync(copy(p), 'utf8')
// Tauri asks the program by `fetch`: what it asks can be answered here instead.
const fake = `(() => {
  const played = window.played = { calls: [], offer: { id: 'content://copy', name: 'Копия', notes: 306 }, slow: 0, failFlush: false }
  let messages = 0
  const answers = {
    start: () => ({ isLocked: false, hasPassword: false, hasVault: sessionStorage.picked === '1', needsBackup: false, vault: null }),
    pick_folder: () => played.offer, is_trial: () => true, use_folder: () => { sessionStorage.picked = '1'; return null },
    save_page: () => true, print: () => null, leave: () => null, set_bars: () => null,
    'plugin:app|register_listener': ({ handler }) => {
      const id = Number(handler.split(':')[1])
      played.back = () => window.__TAURI_INTERNALS__.runCallback(id, { index: messages++, message: { canGoBack: false } })
      return null
    },
  }
  const real = window.fetch.bind(window)
  const answer = (kind, value) => new Response(JSON.stringify(value), { headers: { 'Tauri-Response': kind, 'Content-Type': 'application/json' } })
  window.fetch = async (url, options) => {
    const name = decodeURIComponent(String(url).split('/').at(-1))
    const args = typeof options?.body === 'string' ? JSON.parse(options.body) : {}
    played.calls.push([name, args])
    if (name === 'open_vault' && sessionStorage.away) return answer('error', 'the folder is away')
    if (name === 'flush' && played.failFlush) return answer('error', 'cloud is away')
    if (['catch_up', 'refresh', 'flush'].includes(name) && played.slow) await new Promise((r) => setTimeout(r, played.slow))
    return name in answers ? answer('ok', answers[name](args)) : real(url, options)
  }
})()`
const a = await launch(exe, home, 9340)
const page = () => a.ev(`document.querySelector('#gate').hidden ? ['home','place','pane','quick'].filter(i=>!document.getElementById(i).hidden).join() : 'gate'`)
const on = (id) => a.until(`document.querySelector('#gate').hidden && !document.getElementById('${id}').hidden`)
const back = () => a.ev(`void window.played.back()`)
const note = (t) => `([...document.querySelectorAll('.note')].find(b=>b.querySelector('strong').textContent.endsWith(${JSON.stringify(t)})))`
const button = (t, where = 'dialog') => `([...document.querySelectorAll('${where} button')].find(b=>b.textContent.trim().startsWith(${JSON.stringify(t)})))`
const called = (name) => a.ev(`window.played.calls.filter(c=>c[0]===${JSON.stringify(name)}).length`)
const open = async (t) => { await a.click(note(t)); await a.until(`document.querySelector('#title').textContent===${JSON.stringify(t)} && ['reading','writing','veil'].some(i=>!document.getElementById(i).hidden)`) }
const find = async (t) => { await a.ev(`(()=>{const q=document.querySelector('#query');q.value=${JSON.stringify(t)};q.oninput()})()`); await sleep(300); await a.until(`!!${note(t)}`) }
const hold = async (t) => { await a.click(note(t), 'right'); await a.until(`!!document.querySelector('.sheet')`) }
// A finger that drags the page `sel` up; gives how far it went.
const swipe = async (sel) => {
  const touch = (type, y) => a.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x: 200, y }] })
  await touch('touchStart', 600); for (let y = 570; y >= 240; y -= 30) await touch('touchMove', y); await touch('touchEnd'); await sleep(400)
  return a.ev(`Math.round(document.querySelector(${JSON.stringify(sel)}).scrollTop)`)
}
const isInSight = (sel) => a.ev(`(()=>{const r=document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect();return r.height>0&&r.top>=0&&r.bottom<=innerHeight+1})()`)
const files = () => fs.readdirSync(home + '/vault-copy', { recursive: true }).map((f) => f.replaceAll('\\', '/'))
try {
  await a.unfold()
  await a.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 780, deviceScaleFactor: 2, mobile: true })
  await a.send('Emulation.setTouchEmulationEnabled', { enabled: true })
  await a.send('Page.addScriptToEvaluateOnNewDocument', { source: fake })
  await a.ev(`location.href='/phone.html'`); await sleep(500)
  // The folder is asked for, and once more as it has notes.
  await a.until(`document.querySelector('#gate')?.innerText.includes('Где лежат ваши заметки')`)
  await a.shot('p01-gate.png')
  await a.click('#gate button'); await a.until(`!!document.querySelector('dialog.ask')`)
  check('a trial asks whether it is a copy', (await a.ev(`document.querySelector('dialog').innerText`)).includes('306'))
  await a.shot('p02-copy.png')
  await back(); await a.until(`!document.querySelector('dialog') && !document.querySelector('#gate button').disabled`)
  check('no answer, no folder', await called('use_folder') === 0 && await page() === 'gate')
  await a.click('#gate button'); await a.until(`!!document.querySelector('dialog.ask')`)
  await a.click(button('Да, это копия')); await on('home')
  check('when they were read is told', (await a.ev(`document.querySelector('#sync').textContent`)).startsWith('Обновлено в '))
  check('the notes are shown', await a.ev(`document.querySelectorAll('.note').length`) === 306)
  check('two columns, pinned first', await a.ev(`document.querySelectorAll('.cards.two').length>0 && document.querySelector('#notes h2').textContent.length>0 && document.querySelector('.note strong').textContent.includes('CRLF')`))
  check('secret hidden in list', !(await a.ev(`document.querySelector('#notes').textContent`)).includes('секретноеслово'))
  check('nothing is wider than the phone', await a.ev(`document.documentElement.scrollWidth<=390`))
  await a.shot('p03-home.png')
  const look = `getComputedStyle(${note('CRLF')}).backgroundColor`; const [x, y] = await a.ev(`(()=>{const r=${note('CRLF')}.getBoundingClientRect();return [r.x+20,r.y+20]})()`); const was = await a.ev(look)
  await a.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y }); await sleep(50)
  check('a card that was touched looks as the others', await a.ev(`${note('CRLF')}.matches(':hover')`) && await a.ev(look) === was)
  // A page is as tall as the screen: what is longer scrolls in it.
  check('a finger scrolls the notes', await swipe('#notes') > 200); check('the button for a new note stays in sight', await isInSight('#new-note'))
  await a.ev(`document.querySelector('#notes').scrollTop=0`)
  // Looks and folders.
  await a.click('#as-list'); await a.until(`!document.querySelector('.cards.two')`); check('as a list', true); await a.click('#as-list'); await a.until(`!!document.querySelector('.cards.two')`)
  await a.click('#by-folder'); await a.until(`document.querySelectorAll('.group').length>1`); check('by folders, closed', await a.ev(`document.querySelectorAll('.note').length===0`))
  await a.click(button('Дом', '#notes')); await a.until(`!!${note('Проба')}`); await a.shot('p04-folders.png')
  await a.ev(`location.reload()`); await sleep(400); await on('home')
  check('the look is remembered', await a.ev(`!!${note('Проба')} && document.querySelectorAll('.group').length>1`))
  await a.click('#by-folder'); await a.until(`!document.querySelector('.group')`)
  // Search, and the way back.
  await find('Проба'); await a.until(`document.querySelectorAll('.note').length<306`); check('search finds', await a.ev(`document.querySelectorAll('.note').length<306`))
  await a.ev(`window.played.slow=1500`)
  const t = performance.now(); await a.click(note('Проба')); await on('pane'); await a.until(`!!document.querySelector('#reading input')`)
  check('a note opens before its file is read', performance.now() - t < 700, Math.round(performance.now() - t))
  check('its name', await a.ev(`document.querySelector('#title').textContent`) === 'Проба'); await a.shot('p05-reading.png')
  check('a finger beside a box still hits it', await a.ev(`(()=>{const b=document.querySelector('#reading input'),r=b.getBoundingClientRect();return document.elementFromPoint(r.left-9,r.top+r.height/2)===b})()`))
  check('every button is as large as a finger', await a.ev(`[...document.querySelectorAll('#note-head button')].every(b=>b.offsetWidth>=48&&b.offsetHeight>=48)`))
  await a.click('#reading input'); await sleep(900); await back()
  check('back at once', await page() === 'home')
  await a.until(`window.played.calls.some(c=>c[0]==='flush')`); await sleep(1800)
  check('box ticked in the file', read('Дом/Проба.md').includes('- [x] купить краску'))
  check('search kept', await a.ev(`document.querySelector('#query').value`) === 'Проба')
  await back(); check('back clears the search', await a.ev(`document.querySelector('#query').value===''`) && await page() === 'home')
  await back(); await sleep(100); check('then leaves the program', await called('leave') === 1)
  await a.ev(`window.played.slow=0`)
  // A note longer than the screen.
  const long = files().find((f) => f.endsWith('Заметка 7.md'))
  fs.writeFileSync(copy(long), Array.from({ length: 120 }, (_, i) => `строка ${i}`).join('\n\n'))
  await a.click('#refresh'); await a.until(`document.querySelector('#busy').hidden`)
  await find('Заметка 7'); await open('Заметка 7'); await a.until(`document.querySelector('#reading').textContent.includes('строка 119')`)
  check('a finger scrolls a note that is read', await swipe('#reading') > 200)
  await a.click('#mode'); await a.until(`!document.querySelector('#writing').hidden`); check('the buttons for writing stay in sight', await isInSight('#tools')); await a.shot('p20-long.png')
  check('a finger scrolls a note that is written', await swipe('.cm-scroller') > 200)
  await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); await a.type('!'); await sleep(200)
  check('the caret stays in sight at the end', await a.ev(`(()=>{const c=document.querySelector('.cm-cursor-primary').getBoundingClientRect(),w=document.querySelector('#writing').getBoundingClientRect();return c.top>=w.top&&c.bottom<=w.bottom+1})()`))
  await back(); await on('home'); await a.ev(`document.querySelector('#clear-query').click()`)
  // Writing.
  await find('Заметка 5'); await open('Заметка 5')
  await a.click('#mode'); await a.until(`!document.querySelector('#writing').hidden`); await a.ev(`document.querySelector('.cm-content').focus()`)
  check('every button shows its sign', await a.ev(BARE) === '', await a.ev(BARE))
  await a.key('End', 'End', 2); await a.type('с телефона'); await a.shot('p06-writing.png')
  const f5 = files().find((f) => f.endsWith('Заметка 5.md'))
  await back(); await sleep(600); check('typed text saved on leaving', read(f5).endsWith('с телефона'))
  // A write that fails is told, and tried again.
  await open('Заметка 5')
  if (await a.ev(`document.querySelector('#writing').hidden`)) await a.click('#mode')
  await a.ev(`window.played.failFlush=true; document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); await a.type(' ещё')
  await a.until(`!document.querySelector('#unsaved').hidden`); await back(); await sleep(200)
  check('a failed write is told on every page', await page() === 'home' && await a.ev(`!document.querySelector('#unsaved').hidden`))
  await a.ev(`window.played.failFlush=false`); await a.until(`document.querySelector('#unsaved').hidden`, 9000)
  check('and written later', read(f5).endsWith('с телефона ещё'))
  // The same when it is the file that cannot be written.
  await open('Заметка 5'); fs.chmodSync(copy(f5), 0o444)
  if (await a.ev(`document.querySelector('#writing').hidden`)) await a.click('#mode')
  await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); await a.type(' и ещё')
  await a.until(`!document.querySelector('#unsaved').hidden`); await back(); await sleep(300)
  check('a file that is locked is told too', await a.ev(`!document.querySelector('#unsaved').hidden`) && !read(f5).endsWith('и ещё'))
  fs.chmodSync(copy(f5), 0o666); await a.until(`document.querySelector('#unsaved').hidden`, 9000)
  check('and written once it can be', read(f5).endsWith('с телефона ещё и ещё'))
  // Another text that came to the file meanwhile.
  await open('Заметка 5'); if (await a.ev(`document.querySelector('#writing').hidden`)) await a.click('#mode')
  await a.ev(`document.querySelector('.cm-content').focus()`); await a.key('End', 'End', 2); fs.writeFileSync(copy(f5), 'с ПК'); await a.type(' своё')
  await a.until(`document.querySelector('#toasts').textContent.includes('изменили и в другом месте')`)
  check('a text from elsewhere is told at once', files().some((f) => f.includes('Заметка 5 (conflict') && read(f) === 'с ПК') && read(f5).endsWith('своё') && await page() === 'pane')
  await back()
  await a.ev(`document.querySelector('#clear-query').click()`)
  // A new note.
  await a.click('#new-note'); await on('quick'); await back(); check('an empty page makes nothing', await page() === 'home' && await called('quick_note') === 0)
  await a.click('#new-note'); await on('quick'); await a.click('.chip'); await a.until(`!!document.querySelector('.sheet')`); await a.shot('p07-folder.png')
  await a.click(button('Дом')); await a.until(`document.querySelector('.chip').textContent.includes('Дом')`)
  await a.ev(`document.querySelector('#quick textarea').focus()`); await a.type('Купить молоко'); await a.shot('p08-quick.png')
  await back(); await on('home'); await a.until(`!!${note('Купить молоко')}`)
  check('a new note in its folder', read('Дом/Купить молоко.md') === '# Купить молоко\n\nКупить молоко\n', JSON.stringify(read('Дом/Купить молоко.md')))
  // Words that Android closed the program over.
  await a.click('#new-note'); await a.ev(`document.querySelector('#quick textarea').focus()`); await a.type('черновик')
  await a.ev(`Object.defineProperty(document,'hidden',{value:true,configurable:true});document.dispatchEvent(new Event('visibilitychange'))`); await sleep(300)
  check('rests when out of sight', await called('rest') === 1)
  await a.ev(`location.reload()`); await sleep(400); await on('quick')
  check('a draft is not lost', await a.ev(`document.querySelector('#quick textarea').value`) === 'черновик')
  await back(); await on('home'); await a.until(`!!${note('черновик')}`)
  check('and is gone once it is saved', await a.ev(`localStorage.getItem('quick_draft')`) === null && files().includes('черновик.md'))
  // The menu of a card.
  await hold('черновик'); await a.shot('p09-sheet.png'); await a.click(button('Переместить')); await a.until(`document.querySelectorAll('.sheet').length===1 && !!${button('+ ')}`)
  await a.click(button('+ ')); await a.until(`!!document.querySelector('dialog.ask input')`); await a.type('Новая папка'); await a.key('Enter', 'Enter')
  for (let i = 0; i < 60 && !files().includes('Новая папка/черновик.md'); i++) await sleep(50)
  check('moved to a folder made for it', files().includes('Новая папка/черновик.md') && !files().includes('черновик.md'))
  await sleep(200); await a.click(note('черновик')); await on('pane'); await a.click('#note-menu'); await a.until(`!!document.querySelector('.sheet')`)
  await a.click(button('Удалить в корзину')); await on('home')
  check('a deleted note takes its page with it', !files().includes('Новая папка/черновик.md'))
  // Secret, export.
  await find('Тайная'); await a.click(note('Тайная')); await a.until(`!document.querySelector('#veil').hidden`)
  check('secret veiled', !(await a.ev(`document.querySelector('#pane').textContent`)).includes('секретноеслово'))
  await a.click('#reveal'); await a.until(`document.querySelector('#reading').textContent.includes('секретноеслово')`); await back()
  await find('Проба'); await a.click(note('Проба')); await a.until(`!!document.querySelector('#reading input')`)
  await a.click('#note-menu'); await a.click(button('Экспорт в PDF')); await a.until(`window.played.calls.some(c=>c[0]==='print')`)
  check('paper is laid out for the print window', (await a.ev(`document.querySelector('#print').textContent`)).includes('купить краску'))
  await back(); await sleep(200); check('and taken away with the note', await a.ev(`document.querySelector('#print').childNodes.length`) === 0)
  await a.ev(`document.querySelector('#clear-query').click()`)
  // The drawer and its places.
  await a.click('#open-drawer'); await sleep(100); await a.shot('p10-drawer.png'); await a.click(button('Горячие')); await on('place'); await a.shot('p11-tasks.png')
  await back(); check('back from a view', await page() === 'home')
  for (const [name, file] of [['Обзор', 'p12-overview'], ['Таблица', 'p13-table']]) {
    await a.click('#open-drawer'); await a.click(button(name)); await on('place'); await sleep(150); await a.shot(file + '.png')
    check('fits: ' + name, await a.ev(`document.documentElement.scrollWidth<=390`)); await back()
  }
  await a.click('#open-drawer'); await a.click(button('Дом')); check('a folder from the drawer', await a.ev(`!document.querySelector('#filter').hidden && !!${note('Проба')}`))
  await back(); check('back takes the filter off', await a.ev(`document.querySelector('#filter').hidden`))
  for (const [name, file] of [['Настройки', 'p14-settings'], ['Калькулятор', 'p15-calculator'], ['Архив', 'p16-archive']]) {
    await a.click('#open-drawer'); await a.click(button(name)); await a.until(`!!document.querySelector('dialog')`); await sleep(150); await a.shot(file + '.png')
    if (name === 'Настройки') { await a.click(button('О программе')); check('the address on GitHub', await a.ev(`document.querySelector('.tab-body a')?.href`) === 'https://github.com/nazarenko87-cloud/BloBnot'); await a.shot('p19-about.png') }
    if (name === 'Калькулятор') {
      await a.send('Emulation.setDeviceMetricsOverride', { width: 740, height: 360, deviceScaleFactor: 2, mobile: true }); await sleep(150)
      check('a phone on its side reaches the last key', await a.ev(`(()=>{const d=document.querySelector('.calculator');d.scrollTop=9999;return d.querySelector('footer').getBoundingClientRect().bottom<=innerHeight})()`))
      await a.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 780, deviceScaleFactor: 2, mobile: true })
    }
    await back()
    check('closed by back: ' + name, await a.ev(`!document.querySelector('dialog[open]')`) && await page() === 'home')
  }
  // How much is left to read.
  await a.ev(`window.played.slow=1500`); await a.click('#refresh'); const sync = () => a.ev(`document.querySelector('#sync').textContent`)
  check('a refresh is told at once', await sync() === 'Ищу изменения…')
  const tell = (payload) => a.ev(`window.__TAURI_INTERNALS__.invoke('plugin:event|emit', { event: 'reading', payload: ${JSON.stringify(payload)} })`)
  await tell({ step: 'folders', done: 3, total: 12 }); await a.until(`document.querySelector('#sync').textContent==='Ищу изменения: папка 3 из 12'`)
  await tell({ step: 'notes', done: 5, total: 20 }); await a.until(`document.querySelector('#sync').textContent==='Загружаю заметки: 5 из 20'`); await sleep(300)
  check('the line on top grows with it', Math.abs(await a.ev(`document.querySelector('#busy').getBoundingClientRect().width`) - 390 * 0.625) < 2); await a.shot('p21-reading.png')
  await a.until(`document.querySelector('#sync').textContent.startsWith('Обновлено в ')`); check('and goes when all is read', await a.ev(`document.querySelector('#busy').hidden`)); await a.ev(`window.played.slow=0`)
  // What changed elsewhere comes with a refresh.
  fs.writeFileSync(copy('С ПК.md'), '# С ПК\n\nнаписано на ПК\n')
  const pull = (type, y) => a.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x: 200, y }] })
  await a.ev(`document.querySelector('#notes').scrollTop=0`)
  await pull('touchStart', 200); for (const y of [240, 280, 320, 360]) await pull('touchMove', y); await pull('touchEnd')
  await a.until(`!!${note('С ПК')}`); check('pulling down reads the folder again', true)
  await a.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'dark' }] }); await sleep(100); await a.shot('p17-dark.png')
  // The folder went away: another one can be chosen.
  await a.ev(`sessionStorage.away='1'; location.reload()`); await a.until(`document.querySelector('#gate')?.innerText.includes('Выбрать другую папку')`); await a.shot('p18-away.png')
  const picked = await a.ev(`sessionStorage.removeItem('away'); 0`) + await called('use_folder')
  await a.click(button('Выбрать другую папку', '#gate')); await a.until(`!!document.querySelector('dialog.ask')`); await a.click(button('Да, это копия')); await a.until(`document.querySelectorAll('.note').length>300`)
  check('another folder instead of one that went away', picked === 0 && await page() === 'home')
  // The list goes on as it was in 2.x.
  fs.writeFileSync(home + '/phone_home.json', '{"byFolder":true,"open":["Дом"]}')
  await a.ev(`localStorage.removeItem('phone_home'); location.reload()`); await sleep(400); await on('home')
  check('the look of 2.x is taken over', await a.ev(`!!${note('Проба')} && document.querySelectorAll('.group').length>1`))
  check('no errors in the page', a.logs.length === 0, a.logs.join(' | ').slice(0, 400))
} catch (e) { check('ran to the end', false, e.stack + a.logs.join(' | ').slice(0, 600) + await a.ev('document.body.innerText.slice(0,400)').catch(() => '')); await a.shot('p99-failed.png') }
a.child.kill()
process.exit(failures() ? 1 : 0)
