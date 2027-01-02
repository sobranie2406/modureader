// Capture publisher dialogue colors before the reader overrides paragraph and
// inline styles. Theme changes then touch only the distinct inks in a chapter.
const palettes = new WeakMap()

const luminance = rgb => rgb.reduce((sum, value, i) => {
  const c = value / 255
  return sum + [0.2126, 0.7152, 0.0722][i] *
    (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
}, 0)

function readableInk(rgb, paper) {
  const end = paper < 0.179 ? 255 : 0
  let ink = rgb
  for (let step = 1; step <= 10; step++) {
    const light = luminance(ink)
    if ((Math.max(light, paper) + 0.05) / (Math.min(light, paper) + 0.05) >= 4.5) break
    ink = rgb.map(c => Math.round(c + (end - c) * step / 10))
  }
  return `rgb(${ink.join(', ')})`
}

export function captureTextColors(doc) {
  if (!doc.body || !doc.defaultView || palettes.has(doc)) return
  const inks = new Map()
  const targets = []
  for (const el of doc.body.querySelectorAll('font[color], span[style], span[class], p[style]')) {
    if (el.closest('a, svg, math, pre, code, [role="heading"], h1,h2,h3,h4,h5,h6')) continue
    const color = doc.defaultView.getComputedStyle(el).color
    const match = /^rgb\((\d+),\s*(\d+),\s*(\d+)\)$/.exec(color)
    if (!match) continue
    const rgb = match.slice(1).map(Number)
    // Hard-coded blacks and near-neutral body text must still follow the theme.
    if (Math.max(...rgb) - Math.min(...rgb) < 28) continue
    // A class used only for layout can inherit a tinted body color.
    if (color === doc.defaultView.getComputedStyle(el.parentElement).color) continue
    if (!inks.has(color)) inks.set(color, { name: `--modu-ink-${inks.size}`, rgb })
    targets.push([el, inks.get(color).name])
  }
  // Batch writes after style reads to avoid layout work per line.
  for (const [el, name] of targets) {
    el.setAttribute('data-modu-ink', '')
    el.style.setProperty('--modu-book-ink', `var(${name})`)
  }
  palettes.set(doc, inks)
}

export function updateTextColors(doc, background) {
  const inks = palettes.get(doc)
  if (!inks?.size) return
  const hex = /^#([\da-f]{6})(?:[\da-f]{2})?$/i.exec(background)?.[1] ?? 'ffffff'
  const paper = luminance(hex.match(/../g).map(value => parseInt(value, 16)))
  for (const { name, rgb } of inks.values())
    doc.documentElement.style.setProperty(name, readableInk(rgb, paper))
}
