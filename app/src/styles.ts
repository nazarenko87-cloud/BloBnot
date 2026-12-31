// The colours of the window: the style that 2.x calls Classic Blue.
/** What the colours are for, in their order here. */
export const NAMES = ['page', 'pane', 'list', 'surface', 'accent', 'active', 'border', 'ink', 'muted', 'on-accent']

const LIGHT = '#f1f4f8 #e7edf5 #f7f9fc #ffffff #234e85 #cbd9ea #d4dde8 #243247 #525d6d #ffffff'.split(' ')
const DARK = '#101d31 #142640 #17294a #1b304d #79b3f6 #243f63 #30445e #e8f0fa #a6b7cb #0e1b30'.split(' ')
export const coloursOf = (isDark: boolean) => (isDark ? DARK : LIGHT)
