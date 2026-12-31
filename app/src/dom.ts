/** Only there can a page be printed into a file without asking. */
export const isWindows = navigator.userAgent.includes('Windows')
/** Whether these are the pages of a phone, not the window of a PC. */
export const isPhone = () => document.body.classList.contains('phone')

export const byId = <T extends HTMLElement>(id: string) => document.getElementById(id) as T

/** An element with its properties and children. Texts are never read as HTML. */
export function el<K extends keyof HTMLElementTagNameMap>(
  tag: K, props: Partial<HTMLElementTagNameMap[K]> = {}, ...children: (Node | string)[]
): HTMLElementTagNameMap[K] {
  const element = Object.assign(document.createElement(tag), props)
  element.append(...children)
  return element
}

/** A button with a sign on it instead of words. */
export const iconButton = (sign: string, title: string, onclick: (e: MouseEvent) => void, className = 'icon') =>
  el('button', { type: 'button', className, textContent: sign, title, ariaLabel: title, onclick })
