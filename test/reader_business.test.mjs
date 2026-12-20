// Run with MODU_JSDOM_ROOT pointing to a directory containing node_modules/jsdom.
import test from 'node:test'
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { readFile } from 'node:fs/promises'
import { runInNewContext } from 'node:vm'
const requireDOM = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)
const { JSDOM } = requireDOM('jsdom')
const sourceUris = new Map()
const sourceUri = async name => {
  if (sourceUris.has(name)) return sourceUris.get(name)
  let source = await readFile(new URL(`../assets/foliate-js/src/${name}`, import.meta.url), 'utf8')
  for (const [, dependency] of source.matchAll(/(?:from\s+|import\s+)'\.\/([^']+)'/g)) {
    source = source.replaceAll(`'./${dependency}'`, JSON.stringify(await sourceUri(dependency)))
  }
  const uri = `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`
  sourceUris.set(name, uri)
  return uri
}
const loadSource = async name => import(await sourceUri(name))
const { sanitizeBookDocument } = await loadSource('script_policy.js')
const { makePDF } = await loadSource('pdf.js')
const { getChapterLocation } = await loadSource('progress.js')
const { resolveDocumentReadingMode } = await loadSource('document-reading-mode.js')

test('chapter click setup does not multiply renderer background page-turn listeners', async () => {
  const source = await readFile(new URL('../assets/foliate-js/src/view.js', import.meta.url), 'utf8')
  const clickMethod = source.slice(source.indexOf('  #handleClick(doc) {'), source.indexOf('\n  async addAnnotation('))
  const dom = new JSDOM('<div id="renderer"></div>')
  const renderer = dom.window.document.querySelector('#renderer')
  const View = runInNewContext(`(class {
    events = []; constructor(renderer) { this.renderer = renderer }
    #emit(type, detail) { this.events.push([type, detail]) }
    wire(doc) { this.#handleClick(doc) }
    ${clickMethod}
  })`, {window: {innerWidth:390, isFootNoteOpen:()=>false}})
  const view = new View(renderer)
  for(let i=0;i<9;i++)view.wire(new JSDOM('<p>Chapter</p>').window.document)
  renderer.dispatchEvent(new dom.window.MouseEvent('click', {clientX:300,clientY:500}))
  assert.equal(view.events.length,0,'document setup must not add host click handlers')
  const open = source.slice(source.indexOf('  async open(book) {'), source.indexOf('\n  async init('))
  assert.equal((open.match(/renderer\.addEventListener\('click',/g)||[]).length,1,
    'exactly one host click handler per renderer')
})

test('fixed-layout chapter pages do not reuse book-wide section ordinals', () => {
  assert.deepEqual(getChapterLocation({}, {current: 0, total: 3}), {current: 1, total: 1})
  assert.deepEqual(getChapterLocation({}, {current: 2, total: 3}), {current: 1, total: 1})
  assert.deepEqual(getChapterLocation({page: 1, pages: 12}, {current: 5, total: 20}), {current: 1, total: 10})
  assert.deepEqual(getChapterLocation({page: 10, pages: 12}, {current: 5, total: 20}), {current: 10, total: 10})
})

test('Reader.open navigates once and waits for initialization, for new and resumed books', async () => {
  // Execute the actual Reader.open method with an instrumented renderer. This
  // catches the extra renderer.next() even if it is fire-and-forget.
  const source = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8')
  const openMethod = source.slice(source.indexOf('  async open(file, cfi) {'), source.indexOf('\n  setView(view) {'))
  for (const cfi of [undefined, 'epubcfi(/6/4)']) {
    const events = []
    let releaseInit
    const ready = new Promise(resolve => { releaseInit = resolve })
    const view = {
      book: {resources: {}, get sections() { throw Error('reader opening must not inspect body sections') }},
      addEventListener: () => {},
      renderer: {addEventListener() {}, next: () => { events.push('next') }},
      init: async args => { events.push(['init', args.lastLocation]); await ready; events.push('ready') },
    }
    const Reader = runInNewContext(`(class {
      #onLoad() {} #onRelocate() {} #onClickView() {}
      #doc; #index; #saveOriginalContent() {}
      #onTouchStart() {} #onTouchMove() {} #onTouchEnd() {}
      setView() {}
      installDesktopInput() {}
      ${openMethod}
    })`, {getView: async () => view, importing: false, style: {backgroundColor: '#faf8f2'}, setStyle() {},
      onSetToc: () => events.push('toc'), resolveDocumentReadingMode, callFlutter: async name => {
        assert.equal(name, 'onPdfReadingSettings')
        return {mode: 'standard'}
      }, document: {documentElement: {style: {}}}})
    let completed = false
    const opened = new Reader().open('fixture', cfi).then(() => { completed = true })
    await new Promise(resolve => setImmediate(resolve))
    assert.deepEqual(events, ['toc', ['init', cfi]])
    assert.equal(completed, false)
    releaseInit()
    await opened
    assert.deepEqual(events, ['toc', ['init', cfi], 'ready'])
    assert.equal(completed, true)
  }
})

test('disabled EPUB scripts remove inline/external code, handlers and active URLs', () => {
  const doc = new JSDOM(`<html><head><script src="https://example.com/bad.js"></script><meta http-equiv="refresh" content="0;url=javascript:alert(1)"></head><body onload="alert(1)">
    <script>alert(1)</script><img src="cover.png" onerror="alert(1)"><img id="inline" src="data:image/png;base64,AAAA"><a href="java&#10;script:alert(1)">unsafe</a>
    <a id="safe" href="https://example.com/">safe</a><iframe srcdoc="<script>alert(1)</script>"></iframe>
    <svg><script>alert(1)</script><foreignObject><iframe></iframe></foreignObject></svg><p>Readable text</p></body></html>`).window.document
  sanitizeBookDocument(doc, false)
  assert.equal(doc.querySelectorAll('script,iframe,foreignObject,meta[http-equiv="refresh"]').length, 0)
  assert.equal(doc.querySelector('[onload], [onerror]'), null)
  assert.equal(doc.querySelector('a').getAttribute('href'), null)
  assert.equal(doc.querySelector('#safe').href, 'https://example.com/')
  assert.equal(doc.querySelector('img').getAttribute('src'), 'cover.png')
  assert.equal(doc.querySelector('#inline').getAttribute('src'), 'data:image/png;base64,AAAA')
  assert.match(doc.head.firstChild.getAttribute('content'), /script-src 'none'/)
  assert.match(doc.body.textContent, /Readable text/)
})

test('explicit script opt-in keeps the original content', () => {
  const doc = new JSDOM('<script>enabled()</script><p onclick="enabled()">text</p>').window.document
  sanitizeBookDocument(doc, true)
  assert.equal(doc.querySelectorAll('script').length, 1)
  assert.equal(doc.querySelector('p').getAttribute('onclick'), 'enabled()')
})

test('reflow source-page bridge uses View navigation rather than renderer-only targets', async () => {
  const viewSource = await readFile(new URL('../assets/foliate-js/src/view.js', import.meta.url), 'utf8')
  const bookSource = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8')
  const methods = viewSource.slice(viewSource.indexOf('  resolveNavigation(target) {'),
    viewSource.indexOf('\n  async goToFraction('))
  const bridge = bookSource.slice(bookSource.indexOf('window.goToDocumentOriginalPage ='),
    bookSource.indexOf('// Search has its own origin/previous/next controls'))
  const View = runInNewContext(`(class {
    #sectionProgress; history = {replaceState() {}, pushState() {}, clear() {}};
    #emit() {}
    ${methods}
  })`, {CFI: {isCFI: /^epubcfi\(/}, console: {error() {}}})
  globalThis.document = new JSDOM('').window.document
  globalThis.pdfjsLib = {getDocument: () => ({promise: Promise.resolve({
    numPages: 3, getMetadata: async () => ({info: {}}), getOutline: async () => [],
  })})}
  const pdf = await makePDF(new Blob(['fixture']))
  const imageEpub = {sections: [{}, {}, {}], resolveHref: href => {
    assert.equal(typeof href, 'string', 'EPUB hrefs must not receive renderer targets')
    return {index: 0}
  }}
  for (const book of [pdf, imageEpub]) {
    const view = new View(), visited = [], history = []
    view.book = book
    view.history.replaceState = value => history.push(value)
    view.history.pushState = () => assert.fail('reflow must not create a jump history entry')
    view.renderer = {goTo: async target => {
      const {index} = await target
      visited.push(index)
      view.lastLocation = {cfi: `page-${index}`}
    }}
    const window = {}
    runInNewContext(bridge, {window, reader: {view}})
    for (const page of [1, 2, 1, 0])
      assert.equal(await window.goToDocumentOriginalPage(page), true)
    assert.deepEqual(visited, [1, 2, 1, 0])
    assert.deepEqual(history, ['page-1', 'page-2', 'page-1', 'page-0'])
    for (const page of [-1, 3, 1.5, '1', null])
      assert.equal(await window.goToDocumentOriginalPage(page), false)
    view.renderer.goTo = async () => false
    assert.equal(await window.goToDocumentOriginalPage(1), false)
    assert.equal(history.length, 4, 'failed navigation must not commit progress')
  }
})

test('PDF extraction uses all pages even with a partial outline, without HTML execution', async () => {
  globalThis.document = new JSDOM('').window.document
  globalThis.pdfjsLib = { getDocument: () => ({ promise: Promise.resolve({
    numPages: 3, getMetadata: async () => ({info: {Title: 'Fixture'}}),
    getOutline: async () => [{ title: 'Partial outline', dest: [0], items: [] }],
    getPage: async number => ({getTextContent: async () => ({ items: [{str: `Page ${number} <script>not code</script>`, hasEOL: true}] })}),
  }) }) }
  const book = await makePDF(new Blob(['fixture']))
  assert.equal(book.toc.length, 1)
  assert.equal(book.indexToc.length, 3)
  for (let i = 0; i < 3; i++) {
    assert.deepEqual(await book.resolveHref(book.indexToc[i].href), {index: i})
    const doc = await book.sections[i].createDocument()
    assert.match(doc.body.textContent, new RegExp(`Page ${i+1}`))
    assert.equal(doc.querySelector('script'), null)
  }
  await assert.rejects(book.resolveHref('pdf-page:3'), /out of bounds/)
})

test('headless PDF cover rendering uses print intent and finite dimensions', async () => {
  const dom = new JSDOM('')
  globalThis.document = dom.window.document
  globalThis.innerWidth = 0
  globalThis.innerHeight = 0
  globalThis.devicePixelRatio = 2
  dom.window.HTMLCanvasElement.prototype.getContext = () => ({})
  dom.window.HTMLCanvasElement.prototype.toBlob = function(callback) {
    assert.equal(this.width, 600); assert.equal(this.height, 800)
    callback(new Blob(['cover']))
  }
  let rendered = false
  globalThis.pdfjsLib = { getDocument: () => ({promise: Promise.resolve({
    numPages: 1, getMetadata: async () => ({}), getOutline: async () => null,
    getPage: async () => ({
      getViewport: ({scale}) => ({width: 600 * scale, height: 800 * scale}),
      render: ({intent}) => { assert.equal(intent, 'print'); rendered = true; return {promise: Promise.resolve()} },
    }),
  })}) }
  const book = await makePDF(new Blob(['fixture']))
  assert.equal((await book.getCover()).size, 5)
  assert.equal(rendered, true)
  assert.equal(book.toc.length, 1)
})

test('local PDF import uses range requests and skips the full outline', async () => {
  const url = 'http://127.0.0.1:8080/book/' + '0'.repeat(64) + '.pdf'
  globalThis.pdfjsLib = { getDocument: options => {
    assert.deepEqual(options, { url, disableStream: true, disableAutoFetch: true, rangeChunkSize: 256 * 1024 })
    return { promise: Promise.resolve({
      numPages: 5000, getMetadata: async () => ({ info: { Title: 'Large document' } }),
      getOutline: () => assert.fail('metadata should not load bookmarks'),
    }) }
  } }
  const book = await makePDF(url, { metadataOnly: true })
  assert.equal(book.metadata.title, 'Large document')
  assert.equal(typeof book.getCover, 'function')
  assert.equal(book.indexToc, undefined)
})

test('ArkWeb retries a failed local PDF request once as bytes, including when opening a book', async t => {
  const url = 'http://127.0.0.1:1234/book/' + 'b'.repeat(64) + '.pdf'
  const calls = []
  t.mock.method(globalThis, 'fetch', async address => {
    assert.equal(address, url)
    calls.push('fetch')
    return new Response('%PDF-')
  })
  const error = Object.assign(new Error('Failed to fetch'), { name: 'UnknownErrorException' })
  for (const metadataOnly of [true, false]) {
    calls.length = 0
    globalThis.pdfjsLib = { getDocument: source => {
      if (source.url) {
        calls.push('url')
        return { promise: Promise.reject(error), destroy: async () => { calls.push('destroy') } }
      }
      assert.deepEqual(source.data, new TextEncoder().encode('%PDF-'))
      calls.push('bytes')
      return { promise: Promise.resolve({
        numPages: 3, getMetadata: async () => ({info: {Title: 'Recovered'}}),
        getOutline: async () => { calls.push('outline'); return null },
      }) }
    } }
    const book = await makePDF(url, { metadataOnly, readerPlatform: 'ohos' })
    assert.equal(book.metadata.title, 'Recovered')
    assert.deepEqual(calls, ['url', 'destroy', 'fetch', 'bytes', ...(metadataOnly ? [] : ['outline'])])
  }
})

test('PDF fallback leaves other platforms and document errors alone and never loops', async t => {
  const url = 'http://127.0.0.1:1234/book/' + 'c'.repeat(64) + '.pdf'
  const fetch = t.mock.method(globalThis, 'fetch', async () => new Response('%PDF-'))
  const failure = new TypeError('Failed to fetch')
  for (const [readerPlatform, error, retries] of [
    ['android', failure, 0], ['ios', failure, 0],
    ['ohos', new Error('Invalid PDF structure.'), 0],
    ['ohos', Object.assign(new Error('Password required'), {name: 'PasswordException'}), 0],
    ['ohos', failure, 1],
  ]) {
    let attempts = 0
    globalThis.pdfjsLib = { getDocument: () => {
      assert.ok(++attempts <= 2)
      return {promise: Promise.reject(error), destroy: async () => {}}
    } }
    fetch.mock.resetCalls()
    await assert.rejects(makePDF(url, { readerPlatform }), e => e === error)
    assert.equal(attempts, retries + 1)
    assert.equal(fetch.mock.callCount(), retries)
  }
})

test('ArkWeb opens a real PDF with byte ranges only and rejects truncated reads', {timeout: 5000}, async t => {
  globalThis.pdfjsLib = createRequire(import.meta.url)('../assets/foliate-js/src/vendor/pdfjs/pdf.js')
  const url = 'http://127.0.0.1:1234/book/' + 'd'.repeat(64) + '.pdf'
  const fixture = await readFile(new URL('../docs/qa/2026-09-05/full-audit/fixtures/MODU-QA-text-and-image.pdf', import.meta.url))
  // Move the trailer marker out of the first chunk without changing xref offsets.
  const at = fixture.lastIndexOf('startxref')
  const bytes = Buffer.concat([fixture.subarray(0, at), Buffer.alloc(800000, 32), fixture.subarray(at)])
  const starts = []
  let truncate = false
  let lost = false
  t.mock.method(globalThis, 'fetch', async address => {
    assert.equal(address.split('?')[0], url)
    const [, left, right] = /^(\d+)-(\d+)$/.exec(new URL(address).searchParams.get('moduRange'))
    const start = Number(left), end = Math.min(Number(right) + 1, bytes.length)
    starts.push(start)
    if (lost && start) throw new TypeError('Failed to fetch')
    return new Response(bytes.subarray(start, truncate && start ? end - 1 : end), {
      status: 200, headers: { 'X-Modu-Range': `bytes ${start}-${end - 1}/${bytes.length}` },
    })
  })
  const book = await makePDF(url, {readerPlatform: 'ohos'})
  assert.equal(book.sections.length, 3)
  assert.equal(starts[0], 0)
  assert.ok(starts.some(start => start > 0))
  truncate = true
  await assert.rejects(makePDF(url, {readerPlatform: 'ohos', metadataOnly: true}), /Incomplete PDF range/)
  lost = true
  await assert.rejects(makePDF(url, {readerPlatform: 'ohos'}), /Failed to fetch/)
})

test('actual PDF.js extracts the audited normal fixture and rejects encrypted/broken samples', async () => {
  const require = createRequire(import.meta.url)
  globalThis.pdfjsLib = require('../assets/foliate-js/src/vendor/pdfjs/pdf.js')
  globalThis.document = new JSDOM('').window.document
  const fixture = async name => new Blob([await readFile(new URL(`../docs/qa/2026-09-05/full-audit/fixtures/${name}`, import.meta.url))])
  const book = await makePDF(await fixture('MODU-QA-text-and-image.pdf'))
  assert.equal(book.sections.length, 3)
  assert.deepEqual(book.toc.map(item => item.startPage), [1, 2, 3])
  assert.deepEqual(book.toc.map(item => item.startPercentage), [0, 1 / 3, 2 / 3])
  assert.match((await book.sections[0].createDocument()).body.textContent, /MODU/)
  assert.equal((await book.sections[2].createDocument()).body.textContent.trim(), '')
  await assert.rejects(makePDF(await fixture('MODU-QA-password.pdf')), {name: 'PasswordException'})
  await assert.rejects(makePDF(await fixture('MODU-QA-broken.pdf')))
})

test('fixed-layout navigation reports the requested side, including within the same spread', async () => {
  const dom = new JSDOM('', {resources: 'usable'})
  for (const name of ['document', 'HTMLElement', 'customElements', 'CustomEvent']) {
    globalThis[name] = dom.window[name]
  }
  globalThis.ResizeObserver = class {observe() {} unobserve() {}}
  globalThis.CSSStyleSheet = class {replaceSync() {}}
  // JSDOM does not load iframe resources inside shadow roots. Mount only the
  // test root in light DOM; use the real renderer/frame/navigation logic.
  dom.window.HTMLElement.prototype.attachShadow = function () {
    return document.body.appendChild(document.createElement('div'))
  }
  const { FixedLayout } = await loadSource('fixed-layout.js')
  const layout = new FixedLayout()
  document.body.append(layout)
  layout.getBoundingClientRect = () => ({width: 1200, height: 800})
  const page = 'data:text/html,' + encodeURIComponent('<html><head><meta name="viewport" content="width=600,height=800"></head><body>fixture</body></html>')
  const book = {rendition: {layout: 'pre-paginated'}, sections: Array.from({length: 3}, (_, id) => ({id, load: async () => page}))}
  book.sections[0].pageSpread = 'right'
  layout.open(book)
  const locations = []
  layout.addEventListener('relocate', event => locations.push(event.detail.index))
  await layout.next()
  assert.equal(layout.index, 0)
  await layout.next()
  assert.equal(layout.index, 1)
  await layout.goTo({index: 2})
  assert.equal(layout.index, 2)
  await layout.goTo({index: 1})
  assert.equal(layout.index, 1)
  assert.deepEqual(locations, [0, 1, 2, 1])
  await layout.prevSection()
  assert.equal(layout.index, 0)
  await layout.prevSection()
  assert.equal(layout.index, 0, 'previous chapter stops at the first section')
  await layout.nextSection()
  assert.equal(layout.index, 1)
  await layout.nextSection()
  assert.equal(layout.index, 2, 'chapter navigation selects the other side of a spread')
  await layout.nextSection()
  assert.equal(layout.index, 2, 'next chapter stops at the last section')
  assert.deepEqual(locations, [0, 1, 2, 1, 0, 1, 2])
  layout.destroy()
  dom.window.close()
})

test('an imported percentage resumes through the same section mapping as a reader jump', async () => {
  const source = await readFile(new URL('../assets/foliate-js/src/view.js', import.meta.url), 'utf8')
  const method = source.slice(source.indexOf('  resolveNavigation(target) {'),
    source.indexOf('  #recordNavigation('))
  const View = runInNewContext(`class View {
    #sectionProgress = {getSection: value => [Math.floor(value * 10), value]}
    ${method}
  }; View`)
  const view = new View()
  const target = view.resolveNavigation('modu-fraction:0.420000000000')
  assert.equal(target.index, 4)
  assert.equal(target.anchor, .42)
  for (const malformed of ['1.3', '-0.1', 'Infinity', '0.5x', ''])
    assert.equal(view.resolveNavigation('modu-fraction:' + malformed), undefined)
})

test('PDF page numbering uses embedded labels, then outline destinations', async () => {
  const { detectPdfPageNumbering } = await loadSource('pdf-page-numbering.js')
  const embedded = ['a', 'i', 'ii', '1', '2']
  assert.deepEqual(await detectPdfPageNumbering({
    numPages: 5, getPageLabels: async () => embedded,
  }), { labels: embedded })
  assert.deepEqual(await detectPdfPageNumbering({
    numPages: 40, getPageLabels: async () => null,
  }, [
    { label: '目　录', startPage: 17 },
    { label: '序言', startPage: 21 },
    { label: '第一章', startPage: 23 },
  ]), { contentsStart: 17, bodyStart: 23 })
})

test('printed PDF contents can span pages before the first real chapter', async () => {
  const { detectPdfPageNumbering } = await loadSource('pdf-page-numbering.js')
  const source = pages => ({
    numPages: pages.length,
    getPage: async page => ({
      getTextContent: async () => ({
        items: pages[page - 1].map(str => ({ str, hasEOL: true })),
      }),
    }),
  })
  assert.deepEqual(await detectPdfPageNumbering(source([
    ['Foreword'],
    ['Table of Contents', 'Chapter 1 Introduction ........ 1', 'Chapter 2 ........ 19'],
    ['Chapter 3 ........ 41', 'Chapter 4 ........ 63'],
    [],
    ['Chapter 1', 'Introduction'],
  ])), { contentsStart: 2, bodyStart: 5 })
  assert.deepEqual(await detectPdfPageNumbering(source([
    ['Foreword'],
    ['目 錄', '开篇 1', '小镇 13', '远方 36'],
    ['旧事 29', '后记 80'],
    ['开篇', '这是目录里的第一个章节'],
  ])), { contentsStart: 2, bodyStart: 4 })
  assert.deepEqual(await detectPdfPageNumbering(source([
    [], ['Chapter 1'], ['There is no printed table of contents'],
  ])), {})
  assert.deepEqual(await detectPdfPageNumbering(source([
    ['Contents'], ['Chapter 1 ........ 1', 'Chapter 2 ........ 41'],
  ])), {})
  const prose = ['这篇序言要介绍本书的写作缘起以及大量历史文献的收集过程，经过了多次校对和修订。',
    '在整理本书时，编者得到了许多学者和同事的帮助，在这里向他们一并致以诚挚的感谢。']
  for (const number of ['……59', '59']) {
    assert.deepEqual(await detectPdfPageNumbering(source([
      ['书名'], ['目录', '前言……i', '出发……1', '归来……32'], ['第三章 某个故事', number],
      ['前言', ...prose], prose, ['出发', '故事开始'],
    ])), { contentsStart: 2, bodyStart: 6 })
  }
  assert.deepEqual(await detectPdfPageNumbering(source([[], [], [], []]), [
    { label: '目錄', startPage: 2 }, { label: '第一節', startPage: 4 },
  ]), { contentsStart: 2, bodyStart: 4 })
})
