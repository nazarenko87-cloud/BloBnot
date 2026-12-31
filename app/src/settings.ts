// The window of the settings. They travel with the notes.
import { getVersion } from '@tauri-apps/api/app'
import * as api from './api'
import { openDialog, showError } from './dialogs'
import { el } from './dom'
import { backUp } from './exports'
import { bringAttachments, changePassword, copyAgain } from './gate'
import { tr } from './i18n'
import { change, run, screen } from './state'
import { ACCENTS, STYLES, coloursOf, hasOwnAccent, isAlwaysDark } from './styles'

const SCALES = [0.8, 0.9, 1, 1.1, 1.2, 1.3, 1.5]
type Pairs = [value: string, label: string][]

const row = (label: string, note: string, ...controls: HTMLElement[]) => el('div', { className: 'row' },
  el('div', {}, el('strong', {}, tr(label)), ...(note ? [el('small', {}, tr(note))] : [])), ...controls)

export function openSettings(replaceVault: (copy: () => Promise<void>) => Promise<void>) {
  const body = el('div', { className: 'tab-body' })
  const tabs = el('nav')
  const footer = el('footer')
  let shown = 0
  const set = <K extends keyof api.Settings>(key: K, value: api.Settings[K]) => {
    // Drawn anew also when it failed: the control shows the setting as it is.
    change(() => api.changeSetting(key, value)).catch(showError).finally(draw)
  }
  const choice = (key: 'language' | 'themeMode', pairs: Pairs) => {
    const select = el('select', { onchange: () => set(key, select.value) },
      ...pairs.map(([value, label]) => el('option', { value, textContent: label })))
    select.value = screen.settings[key]
    return select
  }
  const toggle = (key: 'openForReading' | 'livePreview' | 'readableWidth' | 'lineNumbers', label: string, note = '') => {
    const box = el('input', { type: 'checkbox', checked: screen.settings[key], ariaLabel: tr(label) })
    box.onchange = () => set(key, box.checked)
    return row(label, note, box)
  }
  const button = (label: string, job: () => Promise<unknown>) => el('button', { onclick: () => run(job) }, tr(label))
  /** Work with windows of its own, or that goes on for long, leaves this one. */
  const leaving = (label: string, job: () => Promise<unknown>) =>
    el('button', { onclick: () => { dialog.close(); run(job) } }, tr(label))

  const styleButton = ({ id, name }: (typeof STYLES)[number]) => {
    const isDark = isAlwaysDark(id) || matchMedia('(prefers-color-scheme: dark)').matches && screen.settings.themeMode === 'system'
      || screen.settings.themeMode === 'dark'
    const [page, , , surface, accent] = coloursOf(id, screen.settings.accentIndex, isDark)
    const sample = el('i')
    sample.style.background = `linear-gradient(90deg, ${page} 40%, ${surface} 40% 75%, ${accent} 75%)`
    const option = el('button', { onclick: () => set('themeStyle', id) }, sample, tr(name))
    option.setAttribute('aria-pressed', String(screen.settings.themeStyle === id))
    return option
  }
  const accentButton = (colour: string, i: number) => {
    const option = el('button', { className: 'dot', ariaLabel: `${tr('Accent colour')} ${i + 1}`, onclick: () => set('accentIndex', i) })
    option.style.background = colour
    option.setAttribute('aria-pressed', String(screen.settings.accentIndex === i))
    return option
  }
  const scale = () => {
    const now = screen.settings.editorScale
    const steps = [...new Set([...SCALES, now])].sort((a, b) => a - b)
    const select = el('select', { onchange: () => set('editorScale', Number(select.value)) },
      ...steps.map((n) => el('option', { value: String(n), textContent: `${Math.round(n * 100)}%` })))
    select.value = String(now)
    return select
  }

  const pages: [string, () => HTMLElement[]][] = [
    ['Appearance', () => [
      row('Language', 'Saved with the vault, so it follows it to other PCs.',
        choice('language', [['system', tr('As on this computer')], ['en', 'English'], ['ru', 'Русский'], ['uk', 'Українська']])),
      row('Colour mode', '', choice('themeMode', [['system', tr('System')], ['light', tr('Light')], ['dark', tr('Dark')]])),
      el('strong', {}, tr('Theme style')), el('div', { className: 'styles' }, ...STYLES.filter((s) => !s.isOlder).map(styleButton)),
      el('strong', {}, tr('Other styles')), el('div', { className: 'styles' }, ...STYLES.filter((s) => s.isOlder).map(styleButton)),
      ...(hasOwnAccent(screen.settings.themeStyle)
        ? [row('Accent colour', '', el('div', { className: 'accents' }, ...ACCENTS.map(accentButton)))] : []),
    ]],
    ['Editor', () => [
      toggle('openForReading', 'Open notes for reading', 'Ctrl+E switches to editing. A new note always opens for writing.'),
      row('Editor font size', '', scale()),
      toggle('livePreview', 'Live preview', 'Formatted text while you write; Markdown marks show only on the line you are editing.'),
      toggle('readableWidth', 'Readable line width'),
      toggle('lineNumbers', 'Line numbers'),
    ]],
    ['Notes storage', () => [
      row('Backup', 'Saves the whole vault as one .zip file.', leaving('Backup vault (.zip)', backUp)),
      row('Copy of the notes', 'This trial version works only with a copy, your notes stay as they are.',
        leaving('Take a new copy…', () => copyAgain(replaceVault))),
      row('Attachments', 'Brings the files that the copy does not have yet.', leaving('Copy attachments', bringAttachments)),
    ]],
    ['Security', () => [
      row('Launch password', 'Asked when the app starts. Leave empty to remove it.', button('Password…', changePassword)),
    ]],
    ['About', () => {
      const version = el('small')
      void getVersion().then((text) => { version.textContent = text }, () => {})
      return [el('strong', {}, 'BloBnot'), version, el('p', {}, tr('Notes as plain Markdown files in a folder you own.')),
        el('p', {}, tr('Created by Nazarenko Andrii'))]
    }],
  ]
  const draw = () => {
    tabs.replaceChildren(...pages.map(([name], i) => {
      const tab = el('button', { onclick: () => { shown = i; draw() } }, tr(name))
      if (i === shown) tab.setAttribute('aria-current', 'true')
      return tab
    }))
    const top = body.scrollTop
    body.replaceChildren(...pages[shown][1]())
    body.scrollTop = top
    footer.replaceChildren(el('button', { onclick: () => dialog.close() }, tr('Close')))
  }
  const { dialog } = openDialog('settings-window', tr('Settings'), tabs, body, footer)
  draw()
}
