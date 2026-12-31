// What stands in place of the text of a secret note.
import { sign } from './dom'
import { tr } from './i18n'

export const secretText = () => [sign('lock'), ` ${tr('Secret note')}`]
