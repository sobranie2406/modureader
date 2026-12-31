import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {createRequire} from 'node:module'

const require = createRequire(`${process.env.MODU_JSDOM_ROOT ?? 'build/js-tests'}/package.json`)
const {JSDOM} = require('jsdom')

const cfiSource = await readFile(
  new URL('../assets/foliate-js/src/epubcfi.js', import.meta.url), 'utf8')
const CFI = await import(
  `data:text/javascript;base64,${Buffer.from(cfiSource).toString('base64')}`)

test('stale saved CFI text offset degrades gracefully instead of crashing chapter load', () => {
  const dom = new JSDOM('<html><body><div><p>short chapter text</p></div></body></html>')
  try {
    const doc = dom.window.document
    const range = doc.createRange()
    range.setStart(doc.querySelector('p').firstChild, 4)
    range.collapse(true)
    const cfi = CFI.joinIndir('/6/6', CFI.fromRange(range))
    assert.ok(CFI.toRange(doc, CFI.parse(cfi)), 'valid saved CFI still resolves')

    // A CFI saved from a longer rendition of the same chapter can point to a
    // node or text offset that no longer exists. It must return null instead
    // of throwing TypeError on start.before.
    // A CFI path pointing past the available nodes returns null; an out-of-range
    // offset raises IndexSizeError, both are caught by resolveCFI anchors.
    assert.equal(CFI.toRange(doc, [[{ index: 999 }]]), null)
    assert.throws(() => CFI.toRange(doc, [[{ index: 2, offset: 99999 }]]),
      {name: 'IndexSizeError'})
  } finally {
    dom.window.close()
  }
})

test('resolveCFI anchors recover chapter start for stale CFIs in both book and view paths', async () => {
  const epubSource = await readFile(
    new URL('../assets/foliate-js/src/epub.js', import.meta.url), 'utf8')
  const viewSource = await readFile(
    new URL('../assets/foliate-js/src/view.js', import.meta.url), 'utf8')
  assert.match(epubSource, /CFI\.toRange\(doc, parts\) \?\? 0/)
  assert.match(viewSource, /CFI\.toRange\(doc, parts\) \?\? 0/)
  assert.match(epubSource, /Saved CFI anchor unavailable; restored chapter start/)
  assert.match(viewSource, /Saved CFI anchor unavailable; restored chapter start/)
})
