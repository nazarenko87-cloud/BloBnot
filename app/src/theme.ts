import { getCurrentWindow } from '@tauri-apps/api/window'
import { type Settings, setBars } from './api'
import { isPhone } from './dom'
import { NAMES, coloursOf, isAlwaysDark } from './styles'

const systemDark = matchMedia('(prefers-color-scheme: dark)')
let settings: Settings | null = null
systemDark.addEventListener('change', () => { if (settings) applyTheme(settings) })

export function applyTheme(next: Settings) {
  settings = next
  const mode = isAlwaysDark(next.themeStyle) ? 'dark' : next.themeMode
  const isDark = mode === 'dark' || (mode !== 'light' && systemDark.matches)
  const colours = coloursOf(next.themeStyle, next.accentIndex, isDark)
  const root = document.documentElement.style
  NAMES.forEach((name, i) => root.setProperty(`--${name}`, colours[i]))
  root.setProperty('color-scheme', isDark ? 'dark' : 'light')
  root.setProperty('--scale', String(next.editorScale))
  document.body.classList.toggle('readable', next.readableWidth)
  if (isPhone()) return void setBars(colours[NAMES.indexOf('page')], isDark).catch(() => {})
  // Without it only the window's frame keeps the system's colour.
  void getCurrentWindow().setTheme(mode === 'dark' || mode === 'light' ? mode : null).catch(() => {})
}

/** Colours the user can give a folder, as in 2.x. */
export const FOLDER_COLOURS = [
  '#e57373', '#f06292', '#ba68c8', '#9575cd', '#7986cb', '#64b5f6',
  '#4dd0e1', '#4db6ac', '#81c784', '#dce775', '#ffd54f', '#ff8a65',
]
export const folderColour = (n: number | null) =>
  n === null ? null : FOLDER_COLOURS[((n % FOLDER_COLOURS.length) + FOLDER_COLOURS.length) % FOLDER_COLOURS.length]
