import test from 'node:test'
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { EPUB } from '../assets/foliate-js/src/epub.js'
import { convertEpubReadingPosition } from '../assets/foliate-js/src/kosync-epub-position.js'
import { collapse } from '../assets/foliate-js/src/epubcfi.js'

const requireDOM = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)
const { JSDOM } = requireDOM('jsdom')
const { window } = new JSDOM('', { url: 'https://reader.test/' })
for (const name of ['DOMParser', 'HTMLElement', 'customElements', 'NodeFilter'])
  globalThis[name] = window[name]
globalThis.window = window
const { View } = await import('../assets/foliate-js/src/view.js')

const xhtml = body => `<html xmlns="http://www.w3.org/1999/xhtml"><head/><body>${body}</body></html>`
const documents = {
  'META-INF/container.xml': `<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
    <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
    </container>`,
  'book.opf': `<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="id" version="3.0">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
      <dc:identifier id="id">urn:uuid:fixture</dc:identifier><dc:title>Test EPUB</dc:title>
      <dc:language>zh</dc:language>
    </metadata>
    <manifest><item id="one" href="one.xhtml" media-type="application/xhtml+xml"/>
    <item id="two" href="two.xhtml" media-type="application/xhtml+xml"/></manifest>
    <spine><itemref id="first-ref" idref="one"/><itemref id="second-ref" idref="two"/></spine>
    </package>`,
  'one.xhtml': xhtml('<div><p>First paragraph.</p><h2>Heading</h2><p>开头 <em>中😀字与原文</em> 后半段。</p></div>'),
  'two.xhtml': xhtml('<h2>New chapter</h2><p>第二章有自己的位置。</p><p>Space  collapse</p>'),
}

async function openFixture() {
  const book = await new EPUB({ loadText: name => documents[name], getSize: name => documents[name]?.length ?? 0 }).init()
  const live = await book.sections[0].createDocument()
  const view = Object.create(View.prototype)
  view.book = book
  view.renderer = { getContents: () => [{ index: 0, doc: live }] }
  return { book, live, view }
}

test('range CFI with a spine ID round-trips via named siblings and Unicode code points', async () => {
  const { live, view } = await openFixture()
  const text = live.querySelector('em').firstChild
  const range = live.createRange()
  range.setStart(text, 3)
  range.setEnd(live.querySelector('p:last-of-type').lastChild, 2)
  const cfi = view.getCFI(0, range)
  assert.match(cfi, /\[first-ref\]!/)
  assert.match(cfi, /,/)
  view.lastLocation = { cfi }

  const xpointer = await convertEpubReadingPosition(view, cfi, true)
  assert.equal(xpointer, '/body[1]/DocFragment[1]/body[1]/div[1]/p[2]/em[1]/text()[1].2')
  assert.equal(await convertEpubReadingPosition(view, xpointer, false), collapse(cfi))
  assert.equal(await convertEpubReadingPosition(view, '/html/body/DocFragment[1]/body/div/p[2]/em/text().2', false), collapse(cfi))
})

test('the reader resolves another chapter without navigating and preserves second text-node ordinals', async () => {
  const { book, view, live } = await openFixture()
  const second = await book.sections[1].createDocument()
  const cfi = await convertEpubReadingPosition(view, '/body/DocFragment[2]/body/p[1]/text().3', false)
  const target = view.resolveCFI(cfi)
  assert.equal(target.index, 1)
  assert.equal(target.anchor(second).startContainer.nodeValue, '第二章有自己的位置。')
  assert.equal(target.anchor(second).startOffset, 3)
  assert.equal(view.renderer.getContents()[0].doc, live)
  const chapterStart = await convertEpubReadingPosition(view, '/body/DocFragment[2].0', false)
  assert.equal(view.resolveCFI(chapterStart).anchor(second).startContainer, second.body)
  const tail = await convertEpubReadingPosition(view, '/body/DocFragment[1]/body/div/p[2]/text()[2].2', false)
  assert.equal(view.resolveCFI(tail).anchor(live).startContainer.nodeValue, ' 后半段。')
  assert.equal(view.resolveCFI(tail).anchor(live).startOffset, 2)
})

test('reader-owned page runs preserve precise locations across split text', async () => {
  const { live, view } = await openFixture()
  const em = live.querySelector('em')
  for (const text of ['中😀', '字与', '原文']) {
    const run = live.createElementNS(em.namespaceURI, 'modu-page-run')
    run.__moduPageRun = true
    run.textContent = text
    em.append(run)
  }
  em.firstChild.remove()
  const range = live.createRange()
  range.setStart(em.children[1].firstChild, 1)
  range.collapse(true)
  const cfi = view.getCFI(0, range)
  view.lastLocation = { cfi }
  const xp = '/body[1]/DocFragment[1]/body[1]/div[1]/p[2]/em[1]/text()[1].3'
  assert.equal(await convertEpubReadingPosition(view, cfi, true), xp)
  assert.equal(await convertEpubReadingPosition(view, xp, false), cfi)
})

test('ambiguous, stale and invalid positions return no exact location', async () => {
  const { live, view } = await openFixture()
  for (const xp of [
    '/body/DocFragment[3]/body/p[1]',
    '/body/DocFragment[1]/body/div/p[3]/text().0',
    '/body/DocFragment[1]/body/div/p[2]/em/text().99999',
    '/body/DocFragment[1]/body/div/p[2].3',
    '/body/DocFragment[2]/body/p[2]/text().7',
    '/body/DocFragment[1]/body//p',
    '/body/DocFragment[1]abcd',
  ]) assert.equal(await convertEpubReadingPosition(view, xp, false), null, xp)

  const text = live.querySelector('em').firstChild
  const range = live.createRange()
  range.setStart(text, 2)
  range.collapse(true)
  const surrogate = view.getCFI(0, range)
  view.lastLocation = { cfi: surrogate }
  assert.equal(await convertEpubReadingPosition(view, surrogate, true), null)

  range.setStart(text, 3)
  range.collapse(true)
  const cfi = view.getCFI(0, range)
  assert.equal(await convertEpubReadingPosition(view, cfi, true), null)
  view.lastLocation = { cfi }
  text.data = '译文已替换原文'
  assert.equal(await convertEpubReadingPosition(view, cfi, true), null)
})
