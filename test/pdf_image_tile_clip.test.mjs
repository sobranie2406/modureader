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
    rect = [250, 0, 250, 1500], clip = OPS.clip, nested = false,
    dependency = true, extra = [], restore = true} = {}) {
    const operations = [
        [OPS.save], [OPS.constructPath, path, rect], [clip], [OPS.endPath],
        ...(nested ? [[OPS.save]] : []),
        [OPS.transform, ...matrix], ...(dependency ? [[OPS.dependency, 'image']] : []),
        [OPS.paintImageXObject, 'image'], ...(nested ? [[OPS.restore]] : []), ...extra, ...(restore ? [[OPS.restore]] : []),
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

test('Microsoft Print to PDF tiles use a closed path, even-odd clip and flipped image', () => {
    const strip = {
        path: [OPS.moveTo, OPS.lineTo, OPS.lineTo, OPS.lineTo, OPS.closePath],
        rect: [0, 527.679993, 1632, 527.679993, 1632, 791.520020, 0, 791.520020],
        matrix: [1632, 0, 0, -263.839996, 0, 791.520020],
        clip: OPS.eoClip, nested: true,
    }
    for (const dependency of [true, false]) {
        assert.deepEqual(tile({...strip, dependency}), [OPS.save, OPS.constructPath, OPS.endPath,
            OPS.save, OPS.transform, OPS.paintImageXObject, OPS.restore, OPS.restore])
    }
    for (const change of [
        {rect: [0, 527.679993, 1631, 527.679993, 1632, 791.520020, 0, 791.520020]},
        {matrix: [1632, 0, 0, -264, 0, 791.520020]},
        {restore: false}, {extra: [[OPS.fill]]},
    ]) assert.ok(tile({...strip, ...change}).includes(OPS.eoClip))
})
