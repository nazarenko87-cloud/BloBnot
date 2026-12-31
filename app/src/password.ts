// Setting the password that locks the program.
import * as api from './api'
import { ask, toast } from './dialogs'
import { tr } from './i18n'

export async function changePassword() {
  const { hasPassword } = await api.start()
  const now = hasPassword ? [{ label: tr('Current password'), type: 'password' as const }] : []
  const answer = await ask(tr(hasPassword ? 'Change password' : 'Set password'),
    [...now, { label: hasPassword ? tr('New password (empty = remove)') : tr('New password'), type: 'password' },
      { label: tr('New password again'), type: 'password' }],
    tr('Save'), tr('The password locks the window. It does not encrypt the files of the notes.'))
  if (!answer) return
  const again = answer.pop()!
  const next = answer.pop()!
  if (next !== again) return toast(tr('The new passwords differ, nothing was changed'))
  if (!next && !hasPassword) return
  if (!(await api.setPassword(answer[0] ?? '', next))) return toast(tr('Wrong current password'))
  toast(tr(next ? 'Password set — app will lock on next launch' : 'Password removed'))
}
