// How things stand in the text of a note: attachments, fields, reminders.
const ATTACHMENT = /!?\[[^\]\n]*\]\(attachments\/((?:[^()\n]|\([^()\n]*\))+)\)/g
const PICTURE = /\.(png|jpe?g|gif|webp)$/i

/** The file name in a link target; one that is not properly encoded is taken as it is. */
export function decodeName(target: string): string {
  try { return decodeURIComponent(target) } catch { return target }
}

/** What a note says for the attachment `name`. */
export function attachmentLink(name: string): string {
  // Markdown takes a stray bracket for the end of the link.
  const target = encodeURIComponent(name).replaceAll('(', '%28').replaceAll(')', '%29')
  const label = name.replaceAll('[', '(').replaceAll(']', ')')
  return PICTURE.test(name) ? `![${label}](attachments/${target})` : `[📎 ${label}](attachments/${target})`
}

/** Attachments named in a text, each once, in their order. */
export const attachmentsIn = (body: string) =>
  [...new Set([...body.matchAll(ATTACHMENT)].map((found) => decodeName(found[1])))]

export interface Change { from: number; to: number; insert: string }

/** Takes every mention of the attachment `name` out; a line that held nothing else goes whole. */
export function withoutAttachment(body: string, name: string): Change[] {
  return [...body.matchAll(ATTACHMENT)].filter((found) => decodeName(found[1]) === name).map((found) => {
    const [from, to] = [found.index, found.index + found[0].length]
    const isAlone = (from === 0 || body[from - 1] === '\n') && body[to] === '\n'
    return { from, to: isAlone ? to + 1 : to, insert: '' }
  })
}

/** Lines taken by the fields at the top of a note. */
export function fieldLines(lines: string[]): number {
  if (lines[0]?.trimEnd() !== '---') return 0
  return lines.findIndex((line, i) => i > 0 && line.trimEnd() === '---') + 1
}

/** A new empty line among the fields, made at the top if there are none, and the caret on it. */
export function newField(body: string): Change & { caret: number } {
  const lines = body.split('\n')
  const count = fieldLines(lines)
  if (!count) return { from: 0, to: 0, insert: '---\n\n---\n', caret: 4 }
  const at = lines.slice(0, count - 1).join('\n').length + 1
  return { from: at, to: at, insert: '\n', caret: at }
}

const two = (n: number) => String(n).padStart(2, '0')
/** Local time as the files of the vault write it: `2026-12-30T09:05:00.000`. */
export const localIso = (d: Date) =>
  `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}T${two(d.getHours())}:${two(d.getMinutes())}:${two(d.getSeconds())}.000`

export const reminderMark = (when: Date) => `{{remind:${localIso(when)}}}`

/** Rows for a spreadsheet: each cell lands in one of its own. */
export const tsv = (rows: string[][]) => rows.map((row) => row.map((cell) => cell.replace(/\s+/g, ' ').trim()).join('\t')).join('\n')
