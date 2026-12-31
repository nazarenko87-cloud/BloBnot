import fs from 'node:fs'
import { spawn } from 'node:child_process'
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
export async function launch(exe, home, port = 9333, env = {}) {
  port += Number(process.env.PORT_SHIFT ?? 0)
  const t0 = performance.now()
  // A user of its own: the real vault is never offered to a check.
  const user = home + '-user'; for (const d of ['Local', 'Roaming']) fs.mkdirSync(`${user}/AppData/${d}`, { recursive: true })
  // It goes on with a vault it knows. The first start has a check of its own.
  const known = home + '/settings.json'; const vault = home + '/vault-copy'
  if (fs.existsSync(vault) && !fs.existsSync(known)) fs.writeFileSync(known, JSON.stringify({ vault, openedBy3: [vault] }))
  const child = spawn(exe, [], { env: { ...process.env, USERPROFILE: user, ...env, BLOBNOT_HOME: home, WEBVIEW2_USER_DATA_FOLDER: home + '-webview', WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS: `--remote-debugging-port=${port} --lang=ru --disable-features=CalculateNativeWinOcclusion --disable-backgrounding-occluded-windows` }, stdio: 'ignore' })
  process.on('exit', () => child.kill()); child.on('exit', (code, signal) => console.log('     window ended', code, signal, Math.round(performance.now() - t0), 'ms'))
  let target
  for (let i = 0; i < 100 && !target; i++) {
    await sleep(100)
    try { target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page' && t.url.includes('tauri.localhost')) } catch {}
  }
  const ws = new WebSocket(target.webSocketDebuggerUrl)
  await new Promise((r) => { ws.onopen = r })
  let id = 0; const wait = new Map(); const logs = []
  ws.onmessage = (m) => { const d = JSON.parse(m.data)
    if (d.id) { wait.get(d.id)(d); wait.delete(d.id) }
    else if (d.method === 'Runtime.exceptionThrown') logs.push(d.params.exceptionDetails.exception?.description ?? d.params.exceptionDetails.text)
    else if (d.method === 'Log.entryAdded') logs.push(d.params.entry.text) }
  const send = (method, params = {}) => new Promise((r) => { wait.set(++id, r); ws.send(JSON.stringify({ id, method, params })) })
  await send('Runtime.enable'); await send('Log.enable'); await send('Page.enable')
  const ev = async (e) => { const r = (await send('Runtime.evaluate', { expression: e, awaitPromise: true, returnByValue: true })).result
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? 'eval'); return r.result.value }
  const until = async (e, ms = 8000) => { const t = performance.now(); while (performance.now() - t < ms) { if (await ev(e)) return performance.now() - t; await sleep(20) } throw new Error('timeout: ' + e) }
  const key = async (key, code, mod = 0) => { const vk = { Enter: 13, Escape: 27, Tab: 9, ArrowDown: 40, ArrowUp: 38, Backspace: 8, End: 35, Home: 36 }[key] ?? code.replace(/Key/, '').charCodeAt(0)
    const text = key === 'Enter' && !mod ? '\r' : undefined
    await send('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', key, code, modifiers: mod, windowsVirtualKeyCode: vk, text }); await send('Input.dispatchKeyEvent', { type: 'keyUp', key, code, modifiers: mod, windowsVirtualKeyCode: vk }) }
  const type = (text) => send('Input.insertText', { text })
  // A window that has not painted yet drops every click.
  const painted = `performance.getEntriesByName('first-contentful-paint').length`
  const click = async (sel, button = 'left') => { await until(painted); const p = await ev(`(async()=>{const e=${sel.startsWith('(') ? sel : `document.querySelector(${JSON.stringify(sel)})`};for(let y,i=0;i<5&&y!==(y=(e.scrollIntoView({block:'nearest'}),e.getBoundingClientRect().y));i++)await Promise.race([new Promise(requestAnimationFrame),new Promise(d=>setTimeout(d,50))]);const r=e.getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()`)
    for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x: p[0], y: p[1], button, clickCount: 1 }) }
  const shot = async (f) => { const r = await send('Page.captureScreenshot', { format: 'png' }); fs.writeFileSync(f, Buffer.from(r.result.data, 'base64')) }
  /** Opens every folder of the list, as they are folded at first. */
  const unfold = () => until(`(()=>{const folded=document.querySelectorAll('.group[aria-expanded=false]');for(const {dataset} of folded)document.querySelector('.group[data-folder="'+CSS.escape(dataset.folder)+'"]').click();return !folded.length&&document.querySelectorAll('#cards strong').length>300})()`)
  return { child, ev, until, unfold, key, type, click, shot, send, logs, t0, exited: new Promise((r) => child.on('exit', r)) }
}
let bad = 0
export const check = (name, ok, extra = '') => { if (!ok) bad++; console.log(ok ? 'ok  ' : 'FAIL', name, extra) }
/** The buttons with a sign that show none. */
export const BARE = `[...document.querySelectorAll('.icon')].filter(b=>{const s=getComputedStyle(b,'::before');return b.checkVisibility()&&(s.maskImage==='none'||!(parseFloat(s.width)>=14))}).map(b=>b.id||b.className).join()`
export const failures = () => bad
