import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {runInNewContext} from 'node:vm'

// Exercise the bundled operator dispatcher without requiring a native canvas.
const source = await readFile(new URL('../assets/foliate-js/src/vendor/pdfjs/pdf.js', import.meta.url), 'utf8')
const context = {URL}
runInNewContext(source.replace('exports.CanvasGraphics = CanvasGraphics;',
    'globalThis.Graphics = exports.CanvasGraphics = CanvasGraphics;'), context)
const {Graphics, pdfjsLib: {OPS}} = context

function tile({path = [OPS.rectangle], matrix = [250, 0, 0, 1500, 250, 0],
    dependency = true, extra = [], restore = true} = {}) {
    const operations = [
        [OPS.save], [OPS.constructPath, path, [250, 0, 250, 1500]], [OPS.clip], [OPS.endPath],
        [OPS.transform, ...matrix], ...(dependency ? [[OPS.dependency, 'image']] : []),
        [OPS.paintImageXObject, 'image'], ...extra, ...(restore ? [[OPS.restore]] : []),
    ]
    const calls = []
    const graphics = {objs: {has: () => true}}
    for (const [op] of operations) graphics[op] = () => calls.push(op)
    Graphics.prototype.executeOperatorList.call(graphics, {
        fnArray: operations.map(([op]) => op),
        argsArray: operations.map(([, ...args]) => args),
    })
    return calls
}

test('a matching scan tile has only one edge at fractional zoom', () => {
    for (const dependency of [true, false]) {
        assert.deepEqual(tile({dependency}), [OPS.save, OPS.constructPath, OPS.endPath,
            OPS.transform, OPS.paintImageXObject, OPS.restore])
    }
})

test('preserve actual crops, complex paths, shared clips and incomplete operator lists', () => {
    for (const options of [
        {matrix: [251, 0, 0, 1500, 250, 0]}, {matrix: [250, 0, 0, 1500, 249, 0]},
        {matrix: [250, 1, 0, 1500, 250, 0]}, {path: [OPS.rectangle, OPS.rectangle]},
        {path: [OPS.moveTo]}, {extra: [[OPS.fill]]}, {restore: false},
    ]) assert.ok(tile(options).includes(OPS.clip))
})
