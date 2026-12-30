import { invoke } from '@tauri-apps/api/core'

export interface Card {
  path: string; title: string; folder: string; modified: number; size: number
  text: string; isSecret: boolean; isPinned: boolean
}
export interface Tabs { open: string[]; current: string | null }
export interface Settings {
  themeMode: string; themeStyle: string; editorScale: number
  readableWidth: boolean; lineNumbers: boolean; openForReading: boolean
}
export interface Screen {
  notes: Card[]; folders: { name: string; colour: number | null }[]; tabs: Tabs; settings: Settings
  skipped: string[]; conflicts: { title: string; copy: string }[]; saveError: string | null
}
export interface Found {
  path: string; title: string; folder: string; modified: number; isSecret: boolean
  excerpt: [string, string, string] | null
}
export interface Start { isLocked: boolean; hasPassword: boolean; hasCopy: boolean; suggested: string | null }

export const start = () => invoke<Start>('start')
export const unlock = (password: string) => invoke<boolean>('unlock', { password })
/** False when `current` is not the password now; an empty `next` takes it off. */
export const setPassword = (current: string, next: string) => invoke<boolean>('set_password', { current, new: next })
export const openVault = () => invoke<Screen>('open_vault')
/** Number of notes copied from the vault in `from`, which is only read. */
export const copyVault = (from: string) => invoke<number | null>('copy_vault', { from })
export const reload = () => invoke<Screen>('reload')
export const readNote = (path: string, reveal: boolean) =>
  invoke<{ isSecret: boolean; body: string }>('read_note', { path, reveal })
export const selectNote = (path: string) => invoke<Tabs>('select_note', { path })
export const closeTab = (path: string) => invoke<Tabs>('close_tab', { path })
/** Fails when the text was not taken in; with an `error` it only waits to be written. */
export const saveNote = (path: string, base: string, body: string) =>
  invoke<{ card: Card; error: string | null }>('save_note', { path, base, body })
export const flush = () => invoke<void>('flush')
export const search = (query: string) => invoke<Found[]>('search', { query })
export const createNote = (title: string, folder: string) => invoke<Screen>('create_note', { title, folder })
export const renameNote = (path: string, title: string) => invoke<Screen>('rename_note', { path, title })
export const moveNote = (path: string, folder: string) => invoke<Screen>('move_note', { path, folder })
/** Gives the note's title in the trash. */
export const deleteNote = (path: string) => invoke<[string, Screen]>('delete_note', { path })
export const undoDelete = (title: string) => invoke<Screen>('undo_delete', { title })
export const togglePin = (title: string) => invoke<Screen>('toggle_pin', { title })
export const createFolder = (name: string) => invoke<Screen>('create_folder', { name })
export const renameFolder = (name: string, wanted: string) => invoke<Screen>('rename_folder', { name, wanted })
export const deleteFolder = (name: string) => invoke<Screen>('delete_folder', { name })
