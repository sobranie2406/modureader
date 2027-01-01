import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {resolve} from 'node:path'
import {createRequire} from 'node:module'

const require = createRequire(resolve(process.env.MODU_JSDOM_ROOT ?? 'build/js-tests', 'package.json'))
const {JSDOM} = require('jsdom')

const cfiSource = await readFile(
  new URL('../assets/foliate-js/src/epubcfi.js', import.meta.url), 'utf8')
const CFI = await import(
  `data:text/javascript;base64,${Buffer.from(cfiSource).toString('base64')}`)

test('stale CFI nodes return no range and cannot paint an annotation at chapter start', () => {
  const dom = new JSDOM('<html><body><div><p>short chapter text</p></div></body></html>')
  try {
    const doc = dom.window.document
    const range = doc.createRange()
    range.setStart(doc.querySelector('p').firstChild, 4)
    range.collapse(true)
    const cfi = CFI.fromRange(range)
    assert.ok(CFI.toRange(doc, CFI.parse(cfi)), 'valid saved CFI still resolves')

    doc.querySelector('p').remove()
    assert.equal(CFI.toRange(doc, CFI.parse(cfi)), null)
    assert.equal(CFI.toRange(doc, [[]]), null)
  } finally {
    dom.window.close()
  }
})
