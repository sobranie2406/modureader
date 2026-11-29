// Vertical lines flow along the physical x axis. Break between ink bands so a
// wide heading, ruby text or illustration stays on one page when it fits.
export function verticalPageStarts(bands, width) {
  const starts = [0]
  if (!(width > 0) || !Number.isFinite(width)) return starts
  bands.sort((a, b) => a[0] - b[0])
  const merged = []
  for (const [left, right] of bands) {
    const last = merged.at(-1)
    if (last && left < last[1] - .01) last[1] = Math.max(last[1], right)
    else merged.push([left, right])
  }
  let previousEnd = 0
  for (const [left, right] of merged) {
    let start = starts.at(-1)
    if (right > start + width && previousEnd > start) {
      const middleOfGap = (previousEnd + left) / 2
      const earliestFit = Math.min(left, right - width)
      start = Math.min(start + width, Math.max(middleOfGap, earliestFit))
      starts.push(start)
    }
    // An indivisible object wider than the viewport still has to be reachable.
    while (right > start + width) {
      start += width
      starts.push(start)
    }
    previousEnd = right
  }
  return starts
}

export function measureVerticalPages(doc, width, rtl, divisor = 1) {
  // Expanding the iframe moves the starting edge of a right-to-left chapter.
  const rectMapper = () => {
    const root = doc.documentElement.getBoundingClientRect()
    return rtl ? r => ({ left: root.right - r.right, right: root.right - r.left })
      : r => ({ left: r.left - root.left, right: r.right - root.left })
  }
  const mapRect = rectMapper()
  const bands = new Map()
  const add = rect => {
    if (!rect.width || !rect.height) return
    const { left, right } = mapRect(rect)
    if (right > 0) bands.set(left, Math.max(bands.get(left) ?? 0, right))
  }
  const range = doc.createRange()
  const walker = doc.createTreeWalker(doc.body, 4)
  for (let node; (node = walker.nextNode());) {
    if (!node.textContent.trim()) continue
    range.selectNodeContents(node)
    for (const rect of range.getClientRects()) add(rect)
  }
  for (const el of doc.body.querySelectorAll('img,svg,video,canvas,math,iframe'))
    add(el.getBoundingClientRect())

  const leaves = verticalPageStarts([...bands], width / divisor)
  const starts = leaves.filter((_, index) => index % divisor === 0)
  const extent = starts.at(-1) + width
  const offset = page => page <= 0 ? 0 : width + (starts[page - 1] ?? extent)
  const pageAt = x => {
    let low = 0, high = starts.length
    while (low < high) {
      const mid = Math.floor((low + high) / 2)
      if (starts[mid] <= x) low = mid + 1
      else high = mid
    }
    return Math.max(1, low)
  }
  // WebViews can round scrollLeft to whole CSS pixels. Assign the viewport to
  // its nearest stop, while document ranges still use the exact boundary.
  const nearestPage = scroll => {
    if (scroll < width / 2) return 0
    const x = scroll - width
    const page = pageAt(x)
    const next = starts[page] ?? extent
    return x - starts[page - 1] < next - x ? page : page + 1
  }
  return { starts, extent, offset, pageAt, nearestPage, rectMapper }
}
