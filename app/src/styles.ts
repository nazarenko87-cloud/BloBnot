// The colours of the styles of 2.x.
/** What the colours of a style are for, in their order here. */
export const NAMES = ['page', 'pane', 'list', 'surface', 'accent', 'active', 'border', 'ink', 'muted', 'on-accent']

const DARK = '#101d31 #142640 #17294a #1b304d #79b3f6 #243f63 #30445e #e8f0fa #a6b7cb #0e1b30'

/** Styles with all their colours for a light window; dark they are all alike. */
const MODERN: Record<string, [name: string, light: string]> = {
  liteblue: ['Lite Blue', '#edf4fc #f4f8fd #f8fafd #ffffff #1665cb #dcebfa #d5e1ef #172b46 #5b697c #ffffff'],
  classicblue: ['Classic Blue', '#f1f4f8 #e7edf5 #f7f9fc #ffffff #234e85 #cbd9ea #d4dde8 #243247 #525d6d #ffffff'],
  freshgreen: ['Fresh Green', '#f1f8f4 #e8f3ec #f6fbf8 #ffffff #077258 #c8ebdd #d7e8df #233a32 #57675f #ffffff'],
  warmgray: ['Warm Gray', '#f2f2f0 #eaeae7 #f7f7f5 #ffffff #555b63 #e1e3e5 #d8dadd #282d34 #5e636a #ffffff'],
  deepnavy: ['Deep Navy', DARK],
  lightviolet: ['Light Violet', '#f6f2fc #f0eaf9 #faf8fe #ffffff #6c42be #ded2f5 #e2daf0 #302b40 #5e596a #ffffff'],
}

interface Older { name: string; light: [page: string, surface: string]; dark: [page: string, surface: string]; accent?: string }
/** Styles with a page and a surface; the accent is the user's own where there is none. */
const OLDER: Record<string, Older> = {
  petrol: { name: 'Petrol', light: ['#f5f2ea', '#ffffff'], dark: ['#1c2426', '#232d30'] },
  honey: { name: 'Honey', light: ['#f6e7bf', '#fcf3da'], dark: ['#2a2314', '#342c1b'] },
  sky: { name: 'Sky', light: ['#f1f4f8', '#ffffff'], dark: ['#141a2e', '#1d2440'] },
  sage: { name: 'Sage', light: ['#edf4ec', '#ffffff'], dark: ['#1a241c', '#223026'] },
  sand: { name: 'Sand', light: ['#f0e9da', '#fbf7ef'], dark: ['#272016', '#332a1d'] },
  lite: { name: 'Lite', light: ['#f1f1ef', '#f8f8f7'], dark: ['#161616', '#1c1c1c'], accent: 'ink' },
  graphite: { name: 'Graphite', light: ['#b9bcc0', '#c9ccd0'], dark: ['#3b3e43', '#474a50'] },
  lite2: { name: 'Lite 2', light: ['#f2f0ef', '#fafafa'], dark: ['#1d1b1a', '#282626'], accent: '#e95420' },
  whiteblue: { name: 'White Blue', light: ['#eff4fb', '#ffffff'], dark: ['#111827', '#1a2335'], accent: '#3b82f6' },
}

export const ACCENTS = ['#4fd1e0', '#7dd87d', '#e0a34f', '#e07d9a', '#9a7de0', '#4f9ae0', '#e0d24f', '#e07a3f']

export const STYLES = [
  ...Object.entries(MODERN).map(([id, [name]]) => ({ id, name, isOlder: false })),
  ...Object.entries(OLDER).map(([id, { name }]) => ({ id, name, isOlder: true })),
]
export const hasOwnAccent = (id: string) => id in OLDER && !OLDER[id].accent
export const isAlwaysDark = (id: string) => id === 'deepnavy'

const parts = (colour: string) => [1, 3, 5].map((at) => parseInt(colour.slice(at, at + 2), 16))
/** `over` laid on `under` at a strength from 0 to 1. */
export function blend(over: string, under: string, strength: number): string {
  const [a, b] = [parts(over), parts(under)]
  return `#${a.map((n, i) => Math.round(n * strength + b[i] * (1 - strength)).toString(16).padStart(2, '0')).join('')}`
}

function brightness(colour: string): number {
  const [r, g, b] = parts(colour).map((n) => (n / 255 <= 0.03928 ? n / 3294.6 : ((n / 255 + 0.055) / 1.055) ** 2.4))
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
export const contrast = (a: string, b: string) => {
  const [low, high] = [brightness(a), brightness(b)].sort((x, y) => x - y)
  return (high + 0.05) / (low + 0.05)
}

/** The accent, as much nearer to `ink` as it takes to be read on `surface`. */
function readable(accent: string, surface: string, ink: string): string {
  for (let strength = 1; strength > 0; strength -= 0.1) {
    const colour = blend(accent, ink, strength)
    if (contrast(colour, surface) >= 4.5) return colour
  }
  return ink
}

function olderColours({ light, dark, accent }: Older, accentIndex: number, isDark: boolean): string[] {
  const [page, surface] = isDark ? dark : light
  const ink = isDark ? '#e9e9e6' : '#171717'
  const shade = (strength: number) => blend(isDark ? '#ffffff' : '#000000', surface, strength)
  const own = accent ?? ACCENTS[Math.min(Math.max(accentIndex, 0), ACCENTS.length - 1)]
  const read = own === 'ink' ? ink : readable(own, surface, ink)
  const on = contrast(read, '#ffffff') >= contrast(read, '#111111') ? '#ffffff' : '#111111'
  return [page, shade(0.05), shade(0.02), surface, read, blend(read, surface, 0.16), shade(0.16), ink, blend(ink, surface, 0.72), on]
}

/** The colours of a style in the order of `NAMES`; an unknown one is Lite Blue. */
export function coloursOf(id: string, accentIndex: number, isDark: boolean): string[] {
  if (id in OLDER) return olderColours(OLDER[id], accentIndex, isDark)
  return (isDark ? DARK : (MODERN[id] ?? MODERN.liteblue)[1]).split(' ')
}
