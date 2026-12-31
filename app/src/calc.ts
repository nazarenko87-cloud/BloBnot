// The standard calculator, as the one of Windows: from left to right at once,
// `=` again repeats, `%` is of the number before.
export type Key = `${number}` | '.' | '+' | '-' | '*' | '/' | '=' | '%' | 'CE' | 'C' | 'BS' | '1/x' | 'x2' | 'sqrt' | 'neg'
  | 'MC' | 'MR' | 'M+' | 'M-' | 'MS'
type Operator = '+' | '-' | '*' | '/'

const MAX_DIGITS = 16
const SIGNS: Record<Operator, string> = { '+': '+', '-': '−', '*': '×', '/': '÷' }
const isOperator = (key: string): key is Operator => key in SIGNS
const digits = (text: string) => text.replace(/[-.]/g, '').length

/** A result with at most 15 digits, which hides noise like 0.1 + 0.2. Only very large and small ones get an exponent. */
export function formatNumber(n: number): string {
  if (!Number.isFinite(n)) return 'NaN'
  if (n === 0) return '0'
  const size = Math.abs(n)
  if (size >= 1e16 || size < 1e-9) return n.toExponential(9).replace(/\.?0+e/, 'e')
  const text = String(Number(n.toPrecision(15)))
  return text.includes('e') ? Number(text).toFixed(15).replace(/\.?0+$/, '') : text
}

/** `-1234567.5` as `−1,234,567.5`. */
export function formatDisplay(raw: string): string {
  if (raw.includes('e') || raw === 'NaN') return raw.replace('-', '−')
  const [whole, ...rest] = raw.replace('-', '').split('.')
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  return `${raw.startsWith('-') ? '−' : ''}${[grouped, ...rest].join('.')}`
}

/** One more key on the number being typed. */
export function typeKey(entry: string, key: string, limit = MAX_DIGITS): string {
  if (key === 'BS') return /^-?.$/.test(entry) ? '0' : entry.slice(0, -1)
  if (key === 'neg') return entry === '0' ? entry : entry.startsWith('-') ? entry.slice(1) : `-${entry}`
  if (key === '.') return entry.includes('.') ? entry : `${entry}.`
  if (digits(entry) + key.length - 1 >= limit) return entry
  if (entry === '0' || entry === '-0') return key === '00' ? entry : entry.replace('0', key)
  return entry + key
}

function apply(a: number, op: Operator, b: number): number | null {
  if (op === '+') return a + b
  if (op === '-') return a - b
  if (op === '*') return a * b
  return b === 0 ? null : a / b
}

const START = {
  entry: '0', left: null as number | null, op: null as Operator | null, isTyping: false,
  /** Whether the entry counts as the right side of `op`. */
  hasRight: true, isAfterEquals: false, repeat: null as { op: Operator; right: number } | null,
  expression: '', error: null as string | null,
}

export class Calculator {
  private s = { ...START }
  memory: number | null = null

  get display() { return this.s.error ?? formatDisplay(this.s.entry) }
  get expression() { return this.s.error ? '' : this.s.expression }
  get hasError() { return this.s.error !== null }
  /** The number to put into a note, without groups. */
  get plain() { return this.s.error ? null : this.s.entry }
  private get value() { return Number(this.s.entry) }
  private get shown() { return formatDisplay(this.s.entry) }

  press(key: Key) {
    if (this.s.error) {
      this.s = { ...START }
      if (!/^[\d.]$/.test(key)) return
    }
    if (/^[\d.]$/.test(key)) this.type(key)
    else if (isOperator(key)) this.operator(key)
    else if (key === '=') this.equals()
    else if (key === '%') this.percent()
    else if (key === '1/x' || key === 'x2' || key === 'sqrt') this.unary(key)
    else if (key === 'neg') { this.s.entry = typeKey(this.s.entry, key); this.s.hasRight = true }
    else if (key === 'C') this.s = { ...START }
    else if (key === 'CE') { this.s.entry = '0'; this.s.isTyping = false; this.s.hasRight = true; this.leaveResult() }
    else if (key === 'BS') { if (this.s.isTyping) this.s.entry = typeKey(this.s.entry, key); else this.leaveResult() }
    else this.remember(key)
  }

  private leaveResult() {
    if (this.s.isAfterEquals) this.s.expression = ''
    this.s.isAfterEquals = false
  }

  private remember(key: string) {
    if (key === 'MC') this.memory = null
    else if (key === 'MR') { if (this.memory !== null) this.set(this.memory) }
    else {
      const before = key === 'MS' ? 0 : this.memory ?? 0
      this.memory = key === 'M-' ? before - this.value : before + this.value
      this.s.isTyping = false
    }
  }

  private type(key: string) {
    if (!this.s.op) this.leaveResult()
    this.s.entry = typeKey(this.s.isTyping ? this.s.entry : '0', key)
    this.s.isTyping = this.s.hasRight = true
  }

  private set(result: number) {
    this.s.entry = formatNumber(result)
    this.s.isTyping = false
    this.s.hasRight = true
  }

  private fail(error: string) { this.s = { ...START, error } }

  private before() { return this.s.op ? `${formatDisplay(formatNumber(this.s.left!))} ${SIGNS[this.s.op]} ` : '' }

  private operator(key: Operator) {
    if (this.s.op && this.s.hasRight) {
      const result = apply(this.s.left!, this.s.op, this.value)
      if (result === null) return this.fail('Cannot divide by zero')
      this.s.left = result
      this.s.entry = formatNumber(result)
    } else if (!this.s.op) this.s.left = this.value
    Object.assign(this.s, { op: key, hasRight: false, isTyping: false, isAfterEquals: false })
    this.s.expression = this.before().trimEnd()
  }

  private equals() {
    const { op, repeat } = this.s
    const todo = op ? { left: this.s.left!, op, right: this.s.hasRight ? this.value : this.s.left! }
      : repeat ? { left: this.value, ...repeat } : null
    if (!todo) {
      Object.assign(this.s, { expression: `${this.shown} =`, isAfterEquals: true, isTyping: false })
      return
    }
    const result = apply(todo.left, todo.op, todo.right)
    if (result === null) return this.fail('Cannot divide by zero')
    const [left, right] = [todo.left, todo.right].map((n) => formatDisplay(formatNumber(n)))
    this.set(result)
    Object.assign(this.s, {
      expression: `${left} ${SIGNS[todo.op]} ${right} =`, repeat: { op: todo.op, right: todo.right },
      op: null, left: null, isAfterEquals: true,
    })
  }

  /** With + and − a share of the left number: 200 + 10 % is 200 + 20. */
  private percent() {
    const { op, left } = this.s
    this.set(!op ? 0 : (op === '+' || op === '-' ? left! * this.value : this.value) / 100)
    this.s.expression = this.before() + this.shown
  }

  private unary(key: '1/x' | 'x2' | 'sqrt') {
    const n = this.value
    if (key === '1/x' && n === 0) return this.fail('Cannot divide by zero')
    if (key === 'sqrt' && n < 0) return this.fail('Invalid input')
    this.s.expression = this.before() + { '1/x': '1/', x2: 'sqr', sqrt: '√' }[key] + `(${this.shown})`
    this.set(key === '1/x' ? 1 / n : key === 'x2' ? n * n : Math.sqrt(n))
    this.s.isAfterEquals = false
  }
}
