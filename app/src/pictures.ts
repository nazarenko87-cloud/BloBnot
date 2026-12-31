// Pictures in notes: stickers of the program and attached files, no others.
import { convertFileSrc } from '@tauri-apps/api/core'
import { isPhone } from './dom'
import { decodeName } from './marks'

const STICKER = /^assets\/stickers\/[a-z]+\.png$/
const ATTACHED = /^attachments\/(.+\.(?:png|jpe?g|gif|webp|bmp))$/i

export const isSticker = (target: string) => STICKER.test(target)

/** The address of a picture named in a note, or null when it is not shown. */
export function pictureSource(target: string): string | null {
  if (isSticker(target)) return `/${target}`
  // A phone does not reach the attachments yet.
  const attached = isPhone() ? null : ATTACHED.exec(target)
  return attached && convertFileSrc(decodeName(attached[1]), 'attachment')
}
