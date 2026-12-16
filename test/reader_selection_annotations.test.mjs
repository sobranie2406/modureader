import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { runInNewContext } from 'node:vm'

const read = name => readFile(new URL(`../assets/foliate-js/src/${name}.js`, import.meta.url), 'utf8')
test('PDF text selections keep annotation tools; actual footnote selections do not', async () => {
  const source = await read('book')
  const handler = source.slice(source.indexOf('const onSelectionEnd ='), source.indexOf('window.showContextMenu ='))
  for (const isPdf of [false, true]) for (const footnote of [false, true]) {
    const events = []
    const send = runInNewContext(handler + '\nonSelectionEnd', {
      isPdf, window: { isFootNoteOpen: () => footnote },
      callFlutter: (name, value) => events.push({ name, value }),
    })
    send({ text: 'PDF OCR text', cfi: 'saved-anchor', annotationIds: [12] })
    assert.equal(events[0].value.footnote, footnote)
    assert.equal(events[0].value.cfi, 'saved-anchor')
    assert.deepEqual(events[0].value.annotationIds, [12])
  }
})
const cfiModule = `data:text/javascript;base64,${Buffer.from(await read('epubcfi')).toString('base64')}`
const source = (await read('selection-annotations')).replace("'./epubcfi.js'", JSON.stringify(cfiModule))
const { selectionAnnotationIds } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`)
const cfi = (start, end, chapter = 4, node = 2) => `epubcfi(/6/${chapter}!/4/${node},/1:${start},/1:${end})`
test('wavy marks participate in selection deletion', () => {
  const value = cfi(10, 30)
  assert.deepEqual(selectionAnnotationIds(value, [{ value, id: 17, type: 'squiggly' }]), [17])
})
const marks = [
  { id: 1, type: 'highlight', value: cfi(10, 30) },
  { id: 2, type: 'underline', value: cfi(40, 60) },
  { id: 3, type: 'highlight', value: cfi(10, 30, 6) },
  { id: 4, type: 'bookmark', value: cfi(10, 30) },
  { id: 5, type: 'highlight', value: cfi(10, 30, 4, 4) },
]

test('partial, exact, covering and cross-mark selections resolve saved IDs', () => {
  for (const [start, end, expected] of [
    [12, 15, [1]], [10, 30, [1]], [5, 35, [1]], [25, 45, [1, 2]],
    [42, 50, [2]], [0, 70, [1, 2]], [30, 40, []], [0, 10, []],
    [60, 70, []], [15, 15, []],
  ]) assert.deepEqual(selectionAnnotationIds(cfi(start, end), marks), expected)
})

test('different chapters, repeated passages, bookmarks and invalid marks are excluded', () => {
  assert.deepEqual(selectionAnnotationIds(cfi(12, 15, 6), marks), [3])
  assert.deepEqual(selectionAnnotationIds(cfi(12, 15, 4, 4), marks), [5])
  assert.deepEqual(selectionAnnotationIds(cfi(12, 15), [
    ...marks, marks[0], { id: 7, type: 'highlight', value: 'bad' },
    { id: null, type: 'highlight', value: cfi(10, 30) },
    { id: 8, type: 'highlight', value: 'epubcfi(/6/4!/4/2)' },
  ]), [1])
  assert.deepEqual(selectionAnnotationIds('bad', marks), [])
})

test('CFI text/id assertions do not require an identical range string', () => {
  const annotated = { id: 9, type: 'underline',
    value: 'epubcfi(/6/4[chapter]!/4/2[p],/1:10[before,after],/1:30)' }
  assert.deepEqual(selectionAnnotationIds(cfi(15, 20), [annotated]), [9])
})

test('selection event carries intersecting annotation IDs to Flutter', async () => {
  const book = await read('book')
  const start = book.indexOf('const handleSelection = ')
  const end = book.indexOf('\nconst setSelectionHandler', start)
  const range = {}, events = []
  const select = runInNewContext(`${book.slice(start, end)}\nhandleSelection`, {
    getSelectionRange: () => range, style: {}, selectionLanguage: () => 'zh',
    textWithoutRuby: (_range, text) => text,
    getPosition: () => ({ left: 0, right: 1, top: 0, bottom: 1 }),
    buildRangeContextText: () => 'context', onSelectionEnd: e => events.push(e),
  })
  const view = {
    getCFI: () => cfi(12, 15),
    getSelectionAnnotationIds: cfi => selectionAnnotationIds(cfi, marks),
  }
  select(view, { getSelection: () => ({ toString: () => '局部文字' }) }, 1)
  assert.deepEqual(Array.from(events[0].annotationIds), [1])
  assert.equal(events[0].text, '局部文字')
  assert.equal(events[0].cfi, cfi(12, 15))
})
