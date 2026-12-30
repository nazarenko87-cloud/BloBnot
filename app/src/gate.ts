// What comes before the notes: the password and the first copy of the vault.
import { open } from '@tauri-apps/plugin-dialog'
import * as api from './api'
import { byId, countNotes, el } from './dom'
import { ask, confirmed, toast } from './dialogs'

function gate(title: string, ...content: (Node | string)[]) {
  byId('shell').hidden = true
  byId('gate').hidden = false
  byId('gate').replaceChildren(el('div', {}, el('h1', {}, title), ...content))
}

/** The notes could not be opened: nothing is shown but the reason. */
export function showFailure(error: unknown, retry: () => void) {
  gate('Не удалось открыть заметки', el('p', { className: 'error', role: 'alert' }, String(error)),
    el('button', { className: 'accent', onclick: retry }, 'Попробовать ещё раз'))
}

/** Resolves once the right password was given. */
export function askPassword(): Promise<void> {
  return new Promise((done) => {
    const input = el('input', { type: 'password', autofocus: true })
    const wrong = el('p', { className: 'error', role: 'alert' })
    const form = el('form', {}, el('label', {}, 'Пароль', input), wrong, el('button', { className: 'accent' }, 'Открыть'))
    form.onsubmit = async (e) => {
      e.preventDefault()
      try {
        if (await api.unlock(input.value)) return done()
        wrong.textContent = 'Пароль не подходит'
      } catch (error) { wrong.textContent = String(error) }
      input.select()
    }
    gate('BloBnot закрыт', form)
    input.focus()
  })
}

const pickFolder = () => open({ directory: true, title: 'Папка базы, с которой снять копию' })

async function copyFrom(from: string) {
  const count = await api.copyVault(from)
  if (count !== null) toast(`Скопировано: ${countNotes(count)}`)
}

/** Resolves once there is a copy to open. */
export function askForCopy(suggested: string | null): Promise<void> {
  return new Promise((done) => {
    const error = el('p', { className: 'error', role: 'alert' })
    const make = async (from: string | null) => {
      if (!from) return
      error.textContent = ''
      buttons.inert = true
      progress.hidden = false
      try {
        await copyFrom(from)
        done()
      } catch (e) { error.textContent = String(e) }
      buttons.inert = false
      progress.hidden = true
    }
    const progress = el('p', { hidden: true, role: 'status' }, 'Копирую…')
    const buttons = el('div', { className: 'buttons' },
      ...(suggested ? [el('button', { className: 'accent', onclick: () => make(suggested) }, 'Скопировать эту базу')] : []),
      el('button', { onclick: () => { void pickFolder().then(make, (e) => { error.textContent = String(e) }) } }, 'Выбрать другую папку'))
    gate('Нужна копия базы',
      el('p', {}, 'Эта версия пробная и работает только с копией. Ваша база останется как есть: из неё только читаю.'),
      ...(suggested ? [el('p', { className: 'path' }, suggested)] : []), buttons, progress, error)
  })
}

async function changePassword() {
  const { hasPassword } = await api.start()
  const now = hasPassword ? [{ label: 'Пароль сейчас', isPassword: true }] : []
  const answer = await ask(hasPassword ? 'Сменить пароль' : 'Задать пароль',
    [...now, { label: hasPassword ? 'Новый пароль (пустой уберёт его)' : 'Новый пароль', isPassword: true },
      { label: 'Новый пароль ещё раз', isPassword: true }],
    'Сохранить', 'Пароль закрывает окно программы. Сами файлы заметок он не шифрует.')
  if (!answer) return
  const again = answer.pop()!
  const next = answer.pop()!
  if (next !== again) return toast('Новые пароли не совпали, пароль прежний')
  if (!next && !hasPassword) return
  if (!(await api.setPassword(answer[0] ?? '', next))) return toast('Пароль сейчас другой, ничего не изменилось')
  toast(next ? 'Пароль сохранён, спрошу его при следующем запуске' : 'Пароль убран')
}

/** Takes a new copy after a yes; `replace` does it between saving and showing. */
async function copyAgain(replace: (copy: () => Promise<void>) => Promise<void>) {
  const from = (await api.start()).suggested ?? await pickFolder()
  const isSure = from && await confirmed('Снять новую копию?',
    `Копия снимется заново из «${from}». Всё, что вы написали в этой пробной версии, уйдёт в папку vault-copy-previous и пропадёт при следующем снятии копии.`,
    'Снять копию')
  if (from && isSure) await replace(() => copyFrom(from))
}

export const settingsItems = (run: (job: () => Promise<unknown>) => void, replace: Parameters<typeof copyAgain>[0]) => [
  { label: 'Пароль на запуск…', run: () => run(changePassword) },
  { label: 'Снять новую копию базы…', run: () => run(() => copyAgain(replace)) },
]
