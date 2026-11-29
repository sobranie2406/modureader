import { collapse, isCFI } from './epubcfi.js'

const maxPositionLength = 8192
const xhtmlNamespace = 'http://www.w3.org/1999/xhtml'
const prefix = /^\/(?:html(?:\[1\])?\/)?body(?:\[1\])?\/DocFragment(?:\[([1-9]\d*)\])?(?=\/|\.|$)/
const segment = /^(text\(\)|[a-z][a-z0-9_-]*)(?:\[([1-9]\d*)\])?$/
const whitespaceOnly = /^[ \t\r\n]*$/
const uncertainWhitespace = /[\t\r]|[ \n]{2}/

const textChildren = parent => Array.from(parent.childNodes).filter(node =>
  node.nodeType === 3 || node.nodeType === 4)
const elementsNamed = (parent, name) => [...parent.children].filter(node =>
  node.namespaceURI === xhtmlNamespace && node.localName === name)

function stableTextNode(node, siblings) {
  // CRengine can omit formatting whitespace and split text longer than its
  // parser buffer. Neither the node ordinal nor the offset is portable then.
  for (const sibling of siblings) {
    if (sibling.nodeType !== 3 || whitespaceOnly.test(sibling.data) ||
        sibling.length >= 8192) return false
    if (sibling === node) return true
  }
  return false
}

function nativeTextOffset(node, browserOffset) {
  const prefix = node.data.slice(0, browserOffset)
  // Collapsible vs preserved whitespace depends on the publisher's styles in
  // CRengine. A point inside a surrogate pair is likewise not representable.
  if (uncertainWhitespace.test(prefix) ||
      /[\ud800-\udbff]$/.test(prefix) && /^[\udc00-\udfff]/.test(node.data.slice(browserOffset)))
    return null
  return Array.from(prefix).length
}

function browserTextOffset(node, nativeOffset) {
  if (nativeOffset > node.length) return null
  let characters = 0, offset = 0
  for (const character of node.data) {
    if (characters === nativeOffset) break
    characters++
    offset += character.length
  }
  return characters === nativeOffset && nativeTextOffset(node, offset) === nativeOffset
    ? offset : null
}

function pathFromPoint(body, node, offset) {
  const steps = []
  if (node.nodeType === 3) {
    const texts = textChildren(node.parentElement)
    if (!stableTextNode(node, texts)) return null
    offset = nativeTextOffset(node, offset)
    if (offset == null) return null
    steps.push(`text()[${texts.indexOf(node) + 1}]`)
    node = node.parentElement
  } else if (node.nodeType !== 1 || offset !== 0) return null
  while (node && node !== body) {
    const parent = node.parentElement
    const name = node.localName
    if (!parent || node.namespaceURI !== xhtmlNamespace || !segment.test(name)) return null
    steps.push(`${name}[${elementsNamed(parent, name).indexOf(node) + 1}]`)
    node = parent
  }
  if (node !== body) return null
  return `body[1]${steps.length ? '/' + steps.reverse().join('/') : ''}.${offset}`
}

function pointFromPath(body, tail) {
  const point = tail.match(/\.(\d+)$/)
  const offset = Number(point?.[1] ?? 0)
  const path = (point ? tail.slice(0, point.index) : tail)
  if (!Number.isSafeInteger(offset) || (path && !path.startsWith('/'))) return null
  if (!path) return offset === 0 ? { node: body, offset: 0 } : null
  const steps = path.slice(1).split('/')
  if (!/^body(?:\[1\])?$/.test(steps.shift())) return null
  let node = body
  for (const step of steps) {
    const match = step.match(segment)
    if (!match || node.nodeType !== 1) return null
    const ordinal = Number(match[2] ?? 1) - 1
    if (match[1] === 'text()') {
      const texts = textChildren(node)
      node = texts[ordinal]
      if (!node || !stableTextNode(node, texts)) return null
    } else {
      node = elementsNamed(node, match[1])[ordinal]
      if (!node) return null
    }
  }
  const browserOffset = node.nodeType === 3 ? browserTextOffset(node, offset)
    : offset === 0 ? 0 : null
  return browserOffset == null ? null : { node, offset: browserOffset }
}

async function originalChapter(view, index) {
  const { sections, resources } = view.book
  const section = sections[index]
  if (!section) return null
  // Older CRengine versions omit non-XHTML spine steps. In mixed-format
  // books the two devices may therefore disagree on the fragment number.
  const xhtmlFiles = new Set(resources.manifest
    .filter(item => item.mediaType === 'application/xhtml+xml').map(item => item.href))
  if (sections.slice(0, index + 1).some(item => !xhtmlFiles.has(item.id))) return null
  const doc = await section.createDocument?.()
  return doc?.body?.namespaceURI === xhtmlNamespace ? doc : null
}

function sameVisiblePoint(view, index, original, anchor) {
  const doc = view.renderer?.getContents?.().find(content => content.index === index)?.doc
  if (!doc) return true
  const live = anchor(doc)
  const a = original.startContainer, b = live?.startContainer
  if (!b || a.nodeType !== b.nodeType) return false
  const delta = original.startOffset - live.startOffset
  if (a.nodeType !== 3) return delta === 0 && a.localName === b.localName
  // The CFI resolver reconstructs the original text offset across our inline
  // layout runs. A live text node can therefore cover only part of the source.
  const parent = b.parentElement
  return parent?.__moduPageRun || parent?.__moduTextFilter
    ? delta >= 0 && a.data.startsWith(b.data, delta)
    : delta === 0 && a.data === b.data
}

// Resolve through the EPUB package and its original XHTML rather than saved
// numeric CFI steps, which may contain ID assertions and ranges.
export async function convertEpubReadingPosition(view, position, toXPointer) {
  if (!view?.book?.resources?.opf || view.isFixedLayout || view.scannedImageDocument ||
      view.renderer?.isNavigating ||
      typeof position !== 'string' || !position || position.length > maxPositionLength) return null
  const visibleCfi = view.lastLocation?.cfi
  try {
    if (toXPointer) {
      if (!isCFI.test(position) || !position.includes('!') || visibleCfi !== position) return null
      const { index, anchor } = view.resolveCFI(collapse(position))
      if (view.lastLocation?.section?.current != null && view.lastLocation.section.current !== index)
        return null
      const doc = await originalChapter(view, index)
      if (!doc || view.renderer?.isNavigating || view.lastLocation?.cfi !== visibleCfi) return null
      const range = anchor(doc)
      if (!sameVisiblePoint(view, index, range, anchor)) return null
      const path = pathFromPoint(doc.body, range.startContainer, range.startOffset)
      const xpointer = path == null ? null : `/body[1]/DocFragment[${index + 1}]/${path}`
      return xpointer?.length > maxPositionLength ? null : xpointer
    }
    const match = position.match(prefix)
    const index = match ? Number(match[1] ?? 1) - 1 : -1
    if (!Number.isSafeInteger(index) || index < 0) return null
    const doc = await originalChapter(view, index)
    if (view.renderer?.isNavigating || view.lastLocation?.cfi !== visibleCfi) return null
    const target = doc && pointFromPath(doc.body, position.slice(match[0].length))
    if (!target) return null
    const range = doc.createRange()
    range.setStart(target.node, target.offset)
    range.collapse(true)
    const cfi = view.getCFI(index, range)
    const resolved = view.resolveCFI(cfi)
    if (resolved.index !== index || !sameVisiblePoint(view, index, range, resolved.anchor)) return null
    return cfi.length <= maxPositionLength ? cfi : null
  } catch {
    return null
  }
}
