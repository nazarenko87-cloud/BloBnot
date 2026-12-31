import assert from 'node:assert/strict'
import { test } from 'node:test'
import { Calculator, type Key, formatNumber } from '../../src/calc.ts'
import { CATEGORIES, convert } from '../../src/units.ts'

/** Presses the keys as one reads them: digits and signs, named keys in braces. */
function run(keys: string, calculator = new Calculator()) {
  for (const [token, name] of keys.matchAll(/\{([^}]+)\}|\S/g)) calculator.press((name ?? token) as Key)
  return calculator
}

const RESULTS: Record<string, string> = {
  '2+3*4=': '20', '10-4/2=': '3', '0.1+0.2=': '0.3', '1234567.5': '1,234,567.5', '1000000*1000=': '1,000,000,000',
  '5+-2=': '3', '2+3===': '11', '3*2==': '12', '2+3=10=': '13', '5+=': '10', '4{neg}{sqrt}': 'Invalid input',
  '0{1/x}': 'Cannot divide by zero', '5/0=+': '0', '200+10%=': '220', '50*10%=': '5', '10%': '0', '9{sqrt}': '3',
  '12{x2}': '144', '4{1/x}': '0.25', '5{neg}': '−5', '{neg}': '0', '123{BS}': '12', '7{BS}{BS}': '0', '2+3={BS}': '5',
  '1.2.3': '1.23', '.5': '0.5', '5+3{CE}4=': '9', '3{MS}{C}10+{MR}=': '13', '10{MS}5{M+}2{M-}{C}{MR}': '13',
}
for (const [keys, shown] of Object.entries(RESULTS)) {
  test(`${keys} shows ${shown}`, () => assert.equal(run(keys).display, shown))
}

test('the line above tells what was done', () => {
  assert.equal(run('12+7=').expression, '12 + 7 =')
  assert.equal(run('5+3*').expression, '8 ×')
  assert.equal(run('5+3*').display, '8')
  assert.equal(run('2+3=7').expression, '')
  const root = run('10+9{sqrt}')
  assert.equal(root.expression, '10 + √(9)')
  assert.equal(run('=', root).display, '13')
})

test('an error gives nothing to insert and goes with the next digit', () => {
  const failed = run('5/0=')
  assert.deepEqual([failed.hasError, failed.plain], [true, null])
  assert.equal(run('7', failed).display, '7')
})

test('typing stops at 16 digits', () => assert.equal(run('12345678901234567890').plain, '1234567890123456'))

test('C keeps the memory, MC empties it', () => {
  assert.equal(run('5{MS}2+3{C}').memory, 5)
  assert.equal(run('4{MS}{MC}').memory, null)
})

test('numbers have an exponent only at the extremes', () => {
  assert.deepEqual([5, -0.5, 1e20, 1e-7].map(formatNumber), ['5', '-0.5', '1e+20', '0.0000001'])
})

test('units are converted', () => {
  const cases: [string, number, string, string, number][] = [
    ['Length', 1, 'm', 'ft', 3.28084], ['Weight', 16, 'oz', 'lb', 1], ['Temperature', 100, '°C', '°F', 212],
    ['Temperature', 0, 'K', '°C', -273.15], ['Area', 1, 'ha', 'm²', 1e4], ['Volume', 1, 'm³', 'l', 1000],
    ['Speed', 36, 'km/h', 'm/s', 10], ['Time', 2.5, 'h', 'min', 150], ['Data', 1, 'GB', 'MB', 1024],
  ]
  for (const [name, n, from, to, result] of cases) {
    const category = CATEGORIES.find((c) => c.name === name)!
    assert.ok(Math.abs(convert(category, n, from, to) - result) < 1e-5, `${n} ${from} in ${to}`)
  }
  for (const c of CATEGORIES) assert.ok(c.from in c.units && c.to in c.units && c.from !== c.to, c.name)
})
