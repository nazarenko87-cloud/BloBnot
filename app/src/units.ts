// Units of the calculator. Each is so many of the base unit; temperatures have
// scales of their own.
export interface Category { name: string; units: Record<string, number>; from: string; to: string; sample: string; note?: string }

export const CATEGORIES: Category[] = [
  { name: 'Length', from: 'm', to: 'ft', sample: '5',
    units: { mm: .001, cm: .01, m: 1, km: 1000, in: .0254, ft: .3048, yd: .9144, mi: 1609.344 } },
  { name: 'Weight', from: 'kg', to: 'lb', sample: '12',
    units: { mg: 1e-6, g: .001, kg: 1, t: 1000, oz: .028349523125, lb: .45359237 } },
  { name: 'Temperature', from: '°C', to: '°F', sample: '25', units: { '°C': 1, '°F': 1, K: 1 } },
  { name: 'Area', from: 'm²', to: 'ft²', sample: '18',
    units: { 'mm²': 1e-6, 'cm²': 1e-4, 'm²': 1, ha: 1e4, 'km²': 1e6, 'ft²': .09290304, acre: 4046.8564224 } },
  { name: 'Volume', from: 'l', to: 'gal (US)', sample: '20',
    units: { ml: .001, l: 1, 'm³': 1000, 'gal (US)': 3.785411784, 'fl oz (US)': .0295735295625 } },
  { name: 'Speed', from: 'km/h', to: 'mph', sample: '90', units: { 'm/s': 1, 'km/h': 1 / 3.6, mph: .44704, knot: 1852 / 3600 } },
  { name: 'Time', from: 'h', to: 'min', sample: '2.5', units: { s: 1, min: 60, h: 3600, day: 86400, week: 604800 } },
  { name: 'Data', from: 'GB', to: 'MB', sample: '1.5', note: '1 KB = 1024 B, the way Windows counts',
    units: { B: 1, KB: 1024, MB: 1024 ** 2, GB: 1024 ** 3, TB: 1024 ** 4 } },
]

const toCelsius = (n: number, unit: string) => (unit === '°F' ? ((n - 32) * 5) / 9 : unit === 'K' ? n - 273.15 : n)
const fromCelsius = (c: number, unit: string) => (unit === '°F' ? (c * 9) / 5 + 32 : unit === 'K' ? c + 273.15 : c)

export const convert = ({ name, units }: Category, n: number, from: string, to: string) =>
  name === 'Temperature' ? fromCelsius(toCelsius(n, from), to) : (n * units[from]) / units[to]
