// Turns a CSS declaration string (the prototype's inline `style="…"`) into a React style
// object, so the port keeps the prototype's exact declarations. Results are memoised.
const cache = new Map()

function prop(name) {
  if (name.startsWith('--')) return name
  let n = name
  let vendor = false
  if (n.startsWith('-')) { n = n.slice(1); vendor = true }
  n = n.replace(/-([a-z])/g, (_, c) => c.toUpperCase())
  if (vendor) n = n[0].toUpperCase() + n.slice(1)
  return n
}

export function css(str) {
  let o = cache.get(str)
  if (o) return o
  o = {}
  for (const decl of str.split(';')) {
    const i = decl.indexOf(':')
    if (i < 0) continue
    const k = decl.slice(0, i).trim()
    const v = decl.slice(i + 1).trim()
    if (k && v) o[prop(k)] = v
  }
  if (cache.size > 4000) cache.clear()
  cache.set(str, o)
  return o
}
