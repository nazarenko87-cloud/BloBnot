import { getCurrentWindow } from '@tauri-apps/api/window'
import type { Settings } from './api'

const NAMES = ['page', 'pane', 'list', 'surface', 'accent', 'active', 'border', 'ink', 'muted', 'on-accent']

const DARK = '#101d31 #142640 #17294a #1b304d #79b3f6 #243f63 #30445e #e8f0fa #a6b7cb #0e1b30'
/** The styles of 2.x, colours in the order of `NAMES`. The older ones come later. */
const STYLES: Record<string, string> = {
  liteblue: '#edf4fc #f4f8fd #f8fafd #ffffff #1665cb #dcebfa #d5e1ef #172b46 #5b697c #ffffff',
  classicblue: '#f1f4f8 #e7edf5 #f7f9fc #ffffff #234e85 #cbd9ea #d4dde8 #243247 #525d6d #ffffff',
  freshgreen: '#f1f8f4 #e8f3ec #f6fbf8 #ffffff #077258 #c8ebdd #d7e8df #233a32 #57675f #ffffff',
  warmgray: '#f2f2f0 #eaeae7 #f7f7f5 #ffffff #555b63 #e1e3e5 #d8dadd #282d34 #5e636a #ffffff',
  lightviolet: '#f6f2fc #f0eaf9 #faf8fe #ffffff #6c42be #ded2f5 #e2daf0 #302b40 #5e596a #ffffff',
  deepnavy: DARK,
}

const systemDark = matchMedia('(prefers-color-scheme: dark)')
let settings: Settings | null = null
systemDark.addEventListener('change', () => { if (settings) applyTheme(settings) })

export function applyTheme(next: Settings) {
  settings = next
  const mode = next.themeStyle === 'deepnavy' ? 'dark' : next.themeMode
  const isDark = mode === 'dark' || (mode !== 'light' && systemDark.matches)
  const colours = (isDark ? DARK : STYLES[next.themeStyle] ?? STYLES.liteblue).split(' ')
  const root = document.documentElement.style
  NAMES.forEach((name, i) => root.setProperty(`--${name}`, colours[i]))
  root.setProperty('color-scheme', isDark ? 'dark' : 'light')
  root.setProperty('--scale', String(next.editorScale))
  document.body.classList.toggle('readable', next.readableWidth)
  // Without it only the window's frame keeps the system's colour.
  void getCurrentWindow().setTheme(mode === 'dark' || mode === 'light' ? mode : null).catch(() => {})
}

/** Colours the user can give a folder, as in 2.x. */
export const FOLDER_COLOURS = [
  '#e57373', '#f06292', '#ba68c8', '#9575cd', '#7986cb', '#64b5f6',
  '#4dd0e1', '#4db6ac', '#81c784', '#dce775', '#ffd54f', '#ff8a65',
]
