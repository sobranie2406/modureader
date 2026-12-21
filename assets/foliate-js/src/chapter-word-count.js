// Measure original text only, never the live reader DOM or its translations.
function wordCount(text) {
  let count = 0
  const rest = text.replace(
    /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/gu,
    () => { count++; return ' ' })
  return count + (rest.match(/[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*/gu)?.length ?? 0)
}

export function chapterCounter(view) {
  const next = new Map()
  const fragments = new Map()
  const summaries = new Map()
  let previous
  const visit = items => {
    for (const item of items ?? []) {
      if (item.subitems?.length) visit(item.subitems)
      else if (item.href && item.href !== previous) {
        if (previous) next.set(previous, item.href)
        previous = item.href
        const [path, fragment] = item.href.split('#')
        if (fragment) {
          if (!fragments.has(path)) fragments.set(path, new Set())
          fragments.get(path).add(item.href)
        }
      }
    }
  }
  visit(view.book.toc)

  // One XHTML file can hold hundreds of chapters. Keep only numeric offsets,
  // and share the in-flight read when adjacent chapters need the same file.
  async function summarize(index, path) {
    const doc = await view.book.sections[index].createDocument?.()
    if (!doc?.body) return null
    const anchors = new Map()
    for (const href of fragments.get(path) ?? []) {
      const target = await view.resolveNavigation(href)
      const node = target?.anchor?.(doc)
      if (node && target.index === index) anchors.set(node, href)
    }
    const offsets = new Map()
    let text = '', total = 0
    const walk = node => {
      if (node.nodeType === 3) { text += node.data; return }
      if (node.nodeType !== 1 || node.matches('script,style,noscript,template,[hidden],rt,rp')) return
      if (anchors.has(node)) {
        total += wordCount(text)
        text = ''
        offsets.set(anchors.get(node), total)
      }
      const block = node.matches('p,div,li,br,h1,h2,h3,h4,h5,h6')
      if (block) text += ' '
      for (let child = node.firstChild; child; child = child.nextSibling) walk(child)
      if (block) text += ' '
    }
    walk(doc.body)
    return { total: total + wordCount(text), offsets }
  }

  return async href => {
    try {
      const start = await view.resolveNavigation(href)
      const following = next.get(href)
      const end = following && await view.resolveNavigation(following)
      const sections = view.book.sections
      if (!Number.isInteger(start?.index) || start.index < 0 ||
          (following && (!Number.isInteger(end?.index) || end.index < start.index))) return null
      const stop = end?.index ?? sections.length
      let total = 0
      for (let i = start.index; i < sections.length && i <= stop; i++) {
        if (i === stop && !following.split('#')[1]) break
        if (i !== start.index && sections[i].linear === 'no') continue
        const path = (i === stop ? following : href).split('#')[0]
        if (!summaries.has(i)) summaries.set(i, summarize(i, path))
        const summary = await summaries.get(i)
        if (!summary) return null
        const from = i === start.index && href.split('#')[1] ? summary.offsets.get(href) : 0
        const to = i === stop ? summary.offsets.get(following) : summary.total
        if (from == null || to == null || to < from) return null
        total += to - from
      }
      return total || null
    } catch {
      return null
    }
  }
}
