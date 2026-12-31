// Hot tasks: short things to do, apart from the notes.
import * as api from './api'
import { ask, openDialog, showError } from './dialogs'
import { el, iconButton, isPhone } from './dom'
import { day, tr } from './i18n'
import * as pane from './pane'
import { changeHot, run, screen } from './state'
import type { View } from './views'

const columns = { open: el('section'), done: el('section') }

async function edit(task: api.Task) {
  const answer = await ask(tr('Edit task'), [{ label: tr('Text'), value: task.text }], tr('Save'))
  if (answer?.[0].trim()) await changeHot(() => api.editTask(task.id, answer[0]))
}

async function openArchive() {
  const tasks = await pane.enqueue(api.taskArchive)
  const rows = tasks.map((task) =>
    el('li', {}, el('span', {}, task.text), el('small', {}, task.done ? day(new Date(task.done)) : '')))
  const title = tr('Hot tasks archive')
  const close = el('button', { onclick: () => dialog.close() }, tr('Close'))
  const { dialog } = openDialog('shelf', title, el('h2', {}, title),
    el('ul', { className: 'rows' }, ...(rows.length ? rows : [el('li', { className: 'empty' }, tr('Nothing archived yet.'))])),
    el('footer', {}, close))
}

function row(task: api.Task): HTMLElement {
  const isDone = task.done !== null
  const box = el('input', { type: 'checkbox', checked: isDone, ariaLabel: tr(isDone ? 'Back to in progress' : 'Done') })
  box.onchange = () => run(() => changeHot(() => (isDone ? api.reopenTask(task.id) : api.completeTask(task.id))))
  const when = isDone ? day(new Date(task.done!)) : task.created ? tr('added {date}', { date: day(new Date(task.created)) }) : ''
  return el('li', { className: task.id === screen.hot.lastDone ? 'last' : '' }, box, el('span', {}, task.text), el('small', {}, when),
    ...(isDone ? [] : [iconButton('edit', tr('Edit task'), () => run(() => edit(task)))]),
    iconButton('close', tr('Delete task'), () => run(() => changeHot(() => api.deleteTask(task.id)))))
}

function fill(host: HTMLElement, title: string, empty: string, tasks: api.Task[]) {
  host.replaceChildren(el('h2', {}, tr(title, { count: tasks.length })),
    el('ul', { className: 'rows' }, ...(tasks.length ? tasks.map(row) : [el('li', { className: 'empty' }, tr(empty))])))
}

export const tasksView: View = {
  name: 'tasks',
  build(host) {
    const input = el('input', { type: 'text', className: 'hot-line', placeholder: tr('New task — what needs doing?'), ariaLabel: tr('Add task (Enter)') })
    const form = el('form', {}, input, el('button', { className: 'accent' }, tr('Add')))
    form.onsubmit = (e) => {
      e.preventDefault()
      const text = input.value.trim()
      if (!text) return
      // The words stay in the line until they are safe.
      changeHot(() => api.addTask(text)).then(() => { if (input.value.trim() === text) input.value = '' }, showError)
    }
    host.append(el('header', {}, el('h1', { className: 'hot-title' }, tr('Hot tasks')), form,
      el('button', { onclick: () => run(openArchive), title: tr('Done tasks move to the archive after 30 days') }, tr('Archive'))),
    el('div', { className: 'columns' }, columns.open, columns.done))
    // It would bring up the keyboard over the tasks.
    if (!isPhone()) input.focus()
  },
  draw() {
    fill(columns.open, 'In progress · {count}', 'All done. Add a new task above.', screen.hot.open)
    fill(columns.done, 'Done · {count}', 'Nothing done yet.', screen.hot.done)
  },
}
