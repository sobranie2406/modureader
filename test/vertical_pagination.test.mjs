import test from 'node:test'
import assert from 'node:assert/strict'
import { measureVerticalPages, verticalPageStarts } from '../assets/foliate-js/src/vertical-pagination.js'

test('a page break falls between vertical lines, including overlapping ruby and a wide illustration', () => {
  const bands = [[7, 29], [34, 56], [59, 82], [85, 107], [104, 115], [118, 212]]
  const starts = verticalPageStarts(bands, 100)
  assert.equal(starts[0], 0)
  for (const [start, end] of bands)
    assert.ok(starts.some((x, i) => x <= start && (starts[i + 1] ?? x + 100) >= end))
  for (const x of starts.slice(1))
    assert.ok(bands.every(([start, end]) => x <= start || x >= end))
})

test('empty and oversized pages have reachable horizontal stops', () => {
  assert.deepEqual(verticalPageStarts([], 300), [0])
  assert.deepEqual(verticalPageStarts([[0, 750]], 300), [0, 300, 600])
})

test('vertical fallback maps book ranges to the same spread from either reading edge', () => {
  for (const rtl of [true, false]) {
    let origin = 0
    const rect = (a, b) => ({ left: rtl ? origin - b : origin + a,
      right: rtl ? origin - a : origin + b, width: b - a, height: 20 })
    const doc = { documentElement: {getBoundingClientRect: () => ({left: origin, right: origin})},
      createTreeWalker: () => ({ nextNode: () => null }), createRange: () => ({}),
      body: {querySelectorAll: () => Array.from({length: 17}, (_, i) =>
        ({getBoundingClientRect: () => rect(i * 20 + 2, i * 20 + 18)}))} }
    const width = 130.75
    const layout = measureVerticalPages(doc, width, rtl, 2)
    origin = 750
    for (const [i, start] of layout.starts.entries()) {
      assert.equal(layout.offset(i + 1), width + start)
      const mapped = layout.rectMapper()(rect(start + 2, start + 15))
      assert.equal(layout.pageAt(mapped.left), i + 1)
      for (const round of [Math.floor, Math.ceil])
        assert.equal(layout.nearestPage(round(layout.offset(i + 1))), i + 1)
    }
    assert.equal(layout.nearestPage(0), 0)
    assert.equal(layout.nearestPage(Math.floor(width + layout.extent)), layout.starts.length + 1)
    assert.equal(layout.offset(layout.starts.length + 1), width + layout.extent)
  }
})
