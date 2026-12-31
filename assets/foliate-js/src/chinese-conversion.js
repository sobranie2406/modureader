// Both the native ES modules and dist/bundle.js resolve this same local asset.
// Keep the large dictionary and its trie out of the original-text startup path.
let converter, activeMode, generation = 0
export async function setChineseMode(mode) {
  const request = ++generation
  if (mode === activeMode) return true
  let next
  if (mode === 't2s' || mode === 's2t') {
    const { Converter } = await import(/* webpackIgnore: true */ '../src/vendor/opencc.js')
    if (request !== generation) return false
    // Convert glyphs only. Keep regional vocabulary such as 滑鼠 unchanged.
    next = Converter(mode === 't2s' ? {from:'tw', to:'cn'} : {from:'cn', to:'tw'})
  }
  activeMode = mode
  converter = next
  return true
}

export const convertChinese = text => converter && text ? converter(text) : text

// Always convert from the source, including after an ambiguous round trip (髮/發).
const originals = new WeakMap()
export function convertDocument(doc, vertical = false) {
  for (const [node, original] of originals.get(doc) ?? []) node.data = original
  originals.delete(doc)
  if (!doc.body || !converter && !vertical) return
  const changes = new Map()
  // Preserve phrase context across inline markup (头<em>发</em>), but never
  // replace elements or move a link, annotation or CFI to a different node.
  let block, nodes = [], source = ''
  const flush = () => {
    if (!nodes.length) return
    const converted = convertChinese(source)
    let offset = 0
    for (const node of nodes) {
      const end = offset + node.length
      // A length-changing mapping cannot safely be split at the old boundaries.
      let text = nodes.length === 1 ? converted : source.length === converted.length
        ? converted.slice(offset, end) : convertChinese(node.data)
      offset = end
      if (vertical) text = text.replace(/“/g, '『').replace(/”/g, '』').replace(/‘/g, '「').replace(/’/g, '」')
      if (text === node.data) continue
      changes.set(node, node.data)
      node.data = text
    }
    nodes = []
    source = ''
  }
  const walker = doc.createTreeWalker(doc.body, 5) // elements and text
  for (let node; (node = walker.nextNode());) {
    if (node.nodeType === 1) {
      if (node.matches('br,hr,img')) flush()
      continue
    }
    if (node.parentElement?.closest('script,style,textarea,template,code,math,rt,rp')) {
      flush()
      continue
    }
    const owner = node.parentElement?.closest('p,li,blockquote,pre,td,th,h1,h2,h3,h4,h5,h6,div,section,article,aside')
    if (owner !== block) flush()
    block = owner
    nodes.push(node)
    source += node.data
  }
  flush()
  if (changes.size) originals.set(doc, changes)
}
