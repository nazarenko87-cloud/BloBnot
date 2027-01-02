import { Channel, invoke } from '@tauri-apps/api/core'
import { listen } from '@tauri-apps/api/event'

export interface Card {
  path: string; title: string; folder: string; modified: number; size: number
  text: string; isSecret: boolean; isPinned: boolean; glyph: string | null; words: number
  /** Ticked and all boxes. */
  checklist: [number, number] | null
  tags: string[]
  /** Titles it links to, in lower case. */
  links: string[]
  fields: Record<string, string>; lineReminders: number[]
}
/** What went wrong: an English text to translate, and what to fill in. */
export interface Problem { text: string; values: Record<string, string> }
export interface Task { id: number; text: string; done: string | null; created: string | null }
export interface Hot { open: Task[]; done: Task[]; lastDone: number | null; error: Problem | null }
/** One of its own, or of the note called `title` when it has no id. */
export interface Reminder { id: string | null; title: string; when: number }
export type Due = { kind: 'note'; title: string } | { kind: 'line'; path: string; title: string }
  | { kind: 'event'; id: string; title: string }
export type Shelf = 'archive' | 'trash'
export interface Shelved { path: string; title: string; modified: number }
/** `recent` has the paths of the notes opened last, newest first. */
export interface Tabs { open: string[]; current: string | null; recent: string[] }
export interface Settings {
  themeMode: string; editorScale: number; language: string
  livePreview: boolean; readableWidth: boolean; lineNumbers: boolean; openForReading: boolean
}
export interface Screen {
  notes: Card[]; folders: { name: string; colour: number | null }[]; tabs: Tabs; settings: Settings
  skipped: string[]; conflicts: { title: string; copy: string }[]; saveError: Problem | null
  /** Why the cards of a note that moved still have its old place. */
  boardError: Problem | null
  hot: Hot; reminders: Reminder[]
  /** Shown as last seen, before the files were read. */
  isFromCopy: boolean
}
export interface Found {
  path: string; title: string; folder: string; modified: number; isSecret: boolean
  excerpt: [string, string, string] | null
}
export interface Start { isLocked: boolean; hasPassword: boolean; hasVault: boolean; needsBackup: boolean; vault: string | null }

export const start = () => invoke<Start>('start')
export const unlock = (password: string) => invoke<boolean>('unlock', { password })
/** False when `current` is not the password now; an empty `next` takes it off. */
export const setPassword = (current: string, next: string) => invoke<boolean>('set_password', { current, new: next })
export const openVault = () => invoke<Screen>('open_vault')
export const reload = () => invoke<Screen>('reload')
export const readNote = (path: string, reveal: boolean) =>
  invoke<{ isSecret: boolean; body: string }>('read_note', { path, reveal })
export const selectNote = (path: string) => invoke<Tabs>('select_note', { path })
export const closeTab = (path: string) => invoke<Tabs>('close_tab', { path })
/** Fails when the text was not taken in; with an `error` it only waits to be written. */
export const saveNote = (path: string, base: string, body: string) =>
  invoke<{ card: Card; error: Problem | null; hasConflicts: boolean }>('save_note', { path, base, body })
/** The text is in the vault; `flush` writes it and tells whether there are conflicts now. */
export const takeText = (path: string, base: string, body: string) => invoke<Card>('take_text', { path, base, body })
export const flush = () => invoke<boolean>('flush')
/** Shows a note as it was read last; `catchUp` then looks into its file. */
export const showNote = (path: string) => invoke<Tabs>('show_note', { path })
export const catchUp = (path: string) => invoke<void>('catch_up', { path })
/** Reads the vault again without giving its notes. */
export const refresh = () => invoke<void>('refresh')
/** How far the reading of the folder has come: first its folders are looked through, then the changed notes are read. */
export interface Progress { step: 'folders' | 'notes'; done: number; total: number }
export const watchReading = (told: (progress: Progress) => void) => listen<Progress>('reading', (event) => told(event.payload))
/** Before the program goes out of sight. */
export const rest = () => invoke<void>('rest')
/** Nothing is made of an empty page. */
export const quickNote = (title: string, text: string, folder: string) =>
  invoke<Screen>('quick_note', { title, text, folder })
/** Paths of the notes with `query` in the title or the text. */
export const matching = (query: string) => invoke<string[]>('matching', { query })

/** On a phone: a folder the user picked, with the number of its notes. Nothing is changed yet. */
export interface Offer { id: string; name: string | null; notes: number }
export const pickFolder = () => invoke<Offer | null>('pick_folder')
/** The next `openVault` opens this one. */
export const useFolder = (id: string) => invoke<void>('use_folder', { id })
export const isTrial = () => invoke<boolean>('is_trial')
/** False when the user chose no place for it. */
export const savePage = (path: string, body: string) => invoke<boolean>('save_page', { path, body })
export const print = (name: string) => invoke<void>('print', { name })
/** Goes to the background. */
export const leave = () => invoke<void>('leave')
export const setBars = (colour: string, isDark: boolean) => invoke<void>('set_bars', { colour, isDark })

export const search = (query: string) => invoke<Found[]>('search', { query })
export const createNote = (title: string, folder: string, body: string | null = null) =>
  invoke<Screen>('create_note', { title, folder, body })
export const templates = () => invoke<string[]>('templates')
export const useTemplate = (template: string, title: string, folder: string) =>
  invoke<Screen>('use_template', { template, title, folder })
/** How the list of notes on a phone looked in 2.x; null when that was never changed. */
export const looksOf2x = () => invoke<{ byFolder?: unknown; open?: unknown } | null>('looks_of_2x')
export const renameNote = (path: string, title: string) => invoke<Screen>('rename_note', { path, title })
export const moveNote = (path: string, folder: string) => invoke<Screen>('move_note', { path, folder })
/** Gives the note's title in the trash. */
export const deleteNote = (path: string) => invoke<[string, Screen]>('delete_note', { path })
export const undoDelete = (title: string) => invoke<Screen>('undo_delete', { title })
export const togglePin = (title: string) => invoke<Screen>('toggle_pin', { title })
export const createFolder = (name: string) => invoke<Screen>('create_folder', { name })
export const renameFolder = (name: string, wanted: string) => invoke<Screen>('rename_folder', { name, wanted })
export const deleteFolder = (name: string) => invoke<Screen>('delete_folder', { name })
/** Swaps the places of folders, counted as they are listed. */
export const moveFolder = (from: number, to: number) => invoke<Screen>('move_folder', { from, to })
export const setFolderColour = (name: string, colour: number | null) => invoke<Screen>('set_folder_colour', { name, colour })
export const toggleSecret = (title: string) => invoke<Screen>('toggle_secret', { title })
export const setGlyph = (title: string, glyph: string | null) => invoke<Screen>('set_glyph', { title, glyph })
/** An empty `value` takes the field out. */
export const setField = (path: string, key: string, value: string) => invoke<Screen>('set_field', { path, key, value })
export const changeSetting = <K extends keyof Settings>(key: K, value: Settings[K]) =>
  invoke<Screen>('change_setting', { key, value })

export const listBoards = () => invoke<string[]>('list_boards')
export const readBoard = (name: string) => invoke<string>('read_board', { name })
/** Gives the board that a text from elsewhere was kept in, if there was one. */
export const saveBoard = (name: string, base: string, text: string) => invoke<string | null>('save_board', { name, base, text })
export const createBoard = (name: string) => invoke<string>('create_board', { name })
export const renameBoard = (name: string, wanted: string) => invoke<string>('rename_board', { name, wanted })
/** Gives its name in the trash. */
export const trashBoard = (name: string) => invoke<string>('trash_board', { name })
export const restoreBoard = (name: string) => invoke<string>('restore_board', { name })

export const addTask = (text: string) => invoke<Hot>('add_task', { text })
export const editTask = (id: number, text: string) => invoke<Hot>('edit_task', { id, text })
export const completeTask = (id: number) => invoke<Hot>('complete_task', { id })
export const reopenTask = (id: number) => invoke<Hot>('reopen_task', { id })
export const deleteTask = (id: number) => invoke<Hot>('delete_task', { id })
export const taskArchive = () => invoke<Task[]>('task_archive')

export const due = () => invoke<Due | null>('due')
/** Takes the reminder off, or puts it off `until` a local time. */
export const settle = (reminder: Due, until: string | null) => invoke<Screen>('settle', { due: reminder, until })
export const setReminder = (title: string, when: string | null) => invoke<Screen>('set_reminder', { title, when })
export const addEvent = (title: string, when: string) => invoke<Screen>('add_event', { title, when })
export const deleteEvent = (id: string) => invoke<Screen>('delete_event', { id })

export const archiveNote = (path: string) => invoke<Screen>('archive_note', { path })
export const loadShelf = (shelf: Shelf) => invoke<Shelved[]>('load_shelf', { shelf })
export const restoreNote = (shelf: Shelf, path: string) => invoke<Screen>('restore_note', { shelf, path })
export const deleteForever = (shelf: Shelf, paths: string[]) => invoke<void>('delete_forever', { shelf, paths })

export const attachFiles = (paths: string[]) =>
  invoke<{ names: string[]; error: Problem | null }>('attach_files', { paths })
export const attachPicture = (bytes: Uint8Array, kind: string) =>
  invoke<string>('attach_picture', bytes, { headers: { 'x-kind': kind } })
/** Writes a new file called `name` to the downloads; gives where it is. */
export const saveExport = (name: string, bytes: Uint8Array) =>
  invoke<string>('save_export', bytes, { headers: { 'x-name': encodeURIComponent(name) } })
/** The HTML `body` with its pictures inside. */
export const withPictures = (body: string) => invoke<string>('with_pictures', { body })
export const attachmentSizes = (names: string[]) => invoke<(number | null)[]>('attachment_sizes', { names })
export const openAttachment = (name: string) => invoke<void>('open_attachment', { name })
export const saveAttachment = (name: string, to: string) => invoke<void>('save_attachment', { name, to })
/** False when another note names the file, which then stays. */
export const deleteAttachment = (name: string) => invoke<boolean>('delete_attachment', { name })

export const exportHtml = (path: string, body: string) => invoke<string>('export_html', { path, body })
export const exportPdf = (path: string) => invoke<string>('export_pdf', { path })
export const noteContext = (path: string) => invoke<string>('note_context', { path })
/** Gives the path of the archive; `progress` is told the percent done. */
export const backUp = (progress: (percent: number) => void) =>
  invoke<string>('back_up', { onProgress: new Channel<number>(progress) })
