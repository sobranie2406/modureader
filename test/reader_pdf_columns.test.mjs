import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'

const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom')
const load = async name => {
    const source = await readFile(new URL(`../assets/foliate-js/src/${name}.js`, import.meta.url))
    return import('data:text/javascript;base64,' + source.toString('base64'))
}
const { orderPdfTextLayer } = await load('pdf-text-columns')
const cfi = await load('epubcfi')
const { attachPdfZoomInput } = await load('pdf-zoom-input')

function page(t, labels) {
    const dom = new JSDOM('<body><div class="textLayer"></div></body>')
    t.after(() => dom.window.close())
    const doc = dom.window.document, layer = doc.body.firstChild
    const items = labels.split(' ').map(str => ({
        str, dir: 'ltr', width: str[0] === 'H' ? 340 : 100, height: 10,
        transform: [10, 0, 0, 10, {L:0, R:120, T:240, H:0}[str[0]], 500 - 14 * Number(str[1])],
    }))
    const divs = items.map(item => {
        const span = doc.createElement('span')
        span.textContent = item.str
        layer.append(span, doc.createElement('br'))
        return span
    })
    const select = (a, b) => {
        const range = doc.createRange()
        range.setStart(divs[a].firstChild, 0)
        range.setEnd(divs[b].firstChild, divs[b].textContent.length)
        return range
    }
    return { doc, layer, items, divs, select, order: () => orderPdfTextLayer(layer, items, divs) }
}

test('PDF #159: keep captions out of a column and resolve old and new highlights after reload', t => {
    const {doc, layer, order, select} = page(t, 'L1 L2 H0 R1 R2 R3 L3')
    const old = cfi.fromRange(select(3, 5))
    assert.equal(select(0, 6).toString(), 'L1L2H0R1R2R3L3')
    order()
    assert.equal(select(0, 6).toString(), 'L1L2L3')
    assert.equal(select(3, 5).toString(), 'R1R2R3')
    assert.equal(select(1, 4).toString(), 'L2L3R1R2')
    const saved = cfi.fromRange(select(0, 6))
    const reopened = new JSDOM(doc.documentElement.outerHTML)
    t.after(() => reopened.window.close())
    const restore = value => cfi.toRange(reopened.window.document, cfi.parse(value)).toString()
    assert.equal(restore(saved), 'L1L2L3')
    assert.equal(restore(old), 'R1R2R3')
    assert.equal(layer.textContent, 'H0L1L2L3R1R2R3')
})

test('three columns restart after a spanning heading, despite baseline jitter', t => {
    const {layer, items, order} = page(t, 'L1 R1 T1 L2 R2 T2 L3 R3 T3 H4 L5 R5 L6 R6 L7 R7')
    for (const item of items) if (item.str.startsWith('R')) item.transform[5] -= 2
    order()
    assert.equal(layer.textContent, 'L1L2L3R1R2R3T1T2T3H4L5L6L7R5R6R7')
})

test('PDF.js spacer runs and split words stay on their line without moving the painted text', t => {
    const {layer, items, divs, order} = page(t, 'L1 L1 R1 L2 L2 R2 L3 L3 R3')
    for (const i of [0, 3, 6]) {
        items[i].width = 45
        items[i+1].width = 50
        items[i+1].transform[4] = 50
        divs[i].nextSibling.remove()
        divs[i+1].nextSibling.remove()
        divs[i+1].after(layer.ownerDocument.createElement('span'))
        divs[i+1].nextSibling.textContent = ' '
    }
    order()
    assert.equal(layer.textContent.trim(), 'L1L1 L2L2 L3L3 R1R2R3')
    assert.equal(layer.querySelectorAll('br').length, 6)
    assert.equal(layer.firstChild, divs[0])
})

test('single columns, short rows, sparse pages, vertical text and RTL retain the source order', t => {
    for (const change of [
        item => { item.transform[4] = 0 },
        item => { item.width = 14 },
        item => { item.transform[1] = 10 },
        item => { item.dir = 'rtl' },
        item => { item.str = '' },
        item => { item.transform[4] *= .88 },
    ]) {
        const {layer, items, order} = page(t, 'L1 R1 L2 R2 L3 R3')
        const before = layer.outerHTML
        items.forEach(change)
        order()
        assert.equal(layer.outerHTML, before)
    }
})

test('fast mouse drag starting on PDF text yields to selection while box zoom stays explicit', t => {
    const {doc, divs} = page(t, 'L1')
    const events = []
    let boxMode = false
    attachPdfZoomInput(doc, { active: () => true, zoom: () => 1, boxMode: () => boxMode,
        box: () => events.push('box'), pan: () => events.push('pan') })
    const drag = target => {
        for (const [type, x] of [['mousedown', 0], ['mousemove', 25], ['mouseup', 30]]) {
            target.dispatchEvent(new doc.defaultView.MouseEvent(type, {
                bubbles: true, cancelable: true, button: 0, buttons: 1, clientX: x, clientY: x, screenX: x, screenY: x,
            }))
        }
    }
    drag(divs[0])
    assert.deepEqual(events, [])
    drag(doc.body)
    boxMode = true
    drag(divs[0])
    assert.deepEqual(events, ['pan', 'box'])
})

test('releasing in the gutter corrects a selection extended to the end of the layer', t => {
    const {doc, layer, divs, order} = page(t, 'L1 R1 L2 R2 L3 R3')
    order()
    for (const span of divs) {
        const left = span.textContent.startsWith('L') ? 0 : 120
        const top = Number(span.textContent[1]) * 14
        span.getBoundingClientRect = () => ({left, right:left + 100, top, bottom:top + 10, height:10})
    }
    attachPdfZoomInput(doc, {active: () => true, boxMode: () => false})
    const selection = doc.getSelection()
    selection.setBaseAndExtent(divs[0].firstChild, 0, layer, layer.children.length)
    const event = new doc.defaultView.MouseEvent('pointerup', {bubbles:true, clientX:104, clientY:47})
    Object.assign(event, {pointerType:'mouse'})
    layer.dispatchEvent(event)
    assert.equal(selection.toString(), 'L1L2L3')
    assert.equal(selection.focusNode, divs[4].firstChild)
})

test('an isolated full-width heading splits two short groups without triggering reordering', t => {
    const {layer, order} = page(t, 'L1 R1 L2 R2 H3 L4 R4 L5 R5')
    const before = layer.outerHTML
    order()
    assert.equal(layer.outerHTML, before)
})

test('a rotated image credit does not interfere with either column', t => {
    const {layer, items, order, select} = page(t, 'L1 L2 T1 R1 R2 R3 L3')
    items[2].transform = [0, 8, -8, 0, 242, 250]
    order()
    assert.equal(select(0, 6).toString(), 'L1L2L3')
    assert.equal(layer.textContent, 'L1L2L3R1R2R3T1')
})
