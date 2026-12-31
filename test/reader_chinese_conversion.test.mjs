import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import test from 'node:test'
import { convertChinese, convertDocument, setChineseMode } from '../assets/foliate-js/src/chinese-conversion.js'
import { preparePageRuns, restorePageRuns } from '../assets/foliate-js/src/text-page-layout.js'
import { applyTextFilters } from '../assets/foliate-js/src/text-filter.js'
const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom')

test('OpenCC converts mixed text, recognizes phrases and retains the original vocabulary', async () => {
  assert.equal(convertChinese('第一話 形成過程'), '第一話 形成過程')
  await setChineseMode('t2s')
  assert.equal(convertChinese('嚇到呈現半痴呆狀態的幸太，寫信也沒有關係，出聲嘆息。'),
    '吓到呈现半痴呆状态的幸太，写信也没有关系，出声叹息。')
  assert.equal(convertChinese('乾隆、乾燥，台湾的軟體與滑鼠'), '乾隆、干燥，台湾的软体与滑鼠')
  assert.equal(convertChinese('第一話 形成過程'), '第一话 形成过程')
  assert.equal(convertChinese(undefined), undefined)
  await setChineseMode('s2t')
  assert.equal(convertChinese('皇后在后面，头发正在吹干。'), '皇后在後面，頭髮正在吹乾。')
})

test('switching after pagination and filtering preserves original nodes, footnotes and links', async () => {
  const dom = new JSDOM(`<body><p>头发與發展。<a href="#關係">註釋</a></p>
    <aside id="關係">嘆息</aside><style>/* 狀態 */</style><script>const x = "狀態"</script></body>`)
  const doc = dom.window.document
  const original = doc.body.innerHTML
  const node = doc.querySelector('p').firstChild
  for (const [mode, text, note] of [['none','头发與發展。','嘆息'], ['t2s','头发与发展。','叹息'],
    ['s2t','頭髮與發展。','嘆息'], ['none','头发與發展。','嘆息']]) {
    await setChineseMode(mode)
    restorePageRuns(doc)
    applyTextFilters(doc, [])
    convertDocument(doc)
    assert.equal(doc.querySelector('p').firstChild, node)
    assert.equal(node.data, text)
    assert.equal(doc.querySelector('aside').textContent, note)
    assert.equal(doc.querySelector('a').getAttribute('href'), '#關係')
    assert.match(doc.querySelector('script').textContent, /狀態/)
    assert.match(doc.querySelector('style').textContent, /狀態/)
    if (mode === 't2s') applyTextFilters(doc, [{pattern:'发展', filterMode:'text'}])
    preparePageRuns(doc)
  }
  restorePageRuns(doc)
  assert.equal(doc.body.innerHTML, original)
  dom.window.close()
})

test('returning to original while the dictionary loads wins and restores vertical punctuation', async () => {
  const dom = new JSDOM('<body>“嘆息”</body>')
  const doc = dom.window.document
  const pending = setChineseMode('t2s')
  await setChineseMode('none')
  assert.equal(await pending, false)
  convertDocument(doc, true)
  assert.equal(doc.body.textContent, '『嘆息』')
  convertDocument(doc)
  assert.equal(doc.body.textContent, '“嘆息”')
  dom.window.close()
})

test('inline styles preserve phrase context without joining across paragraphs or breaks', async () => {
  const dom = new JSDOM('<body><p>头<em>发</em>与发展</p><p>头<br>发</p><p>头</p><p>发</p><pre>乾<b>隆</b>与乾燥</pre></body>')
  const doc = dom.window.document
  const original = doc.body.innerHTML
  await setChineseMode('s2t')
  convertDocument(doc)
  assert.equal(doc.querySelector('em').textContent, '髮')
  assert.equal(doc.querySelectorAll('p')[1].textContent, '頭發')
  assert.equal(doc.querySelectorAll('p')[3].textContent, '發')
  await setChineseMode('t2s')
  convertDocument(doc)
  assert.equal(doc.querySelector('pre').textContent, '乾隆与干燥')
  await setChineseMode('none')
  convertDocument(doc)
  assert.equal(doc.body.innerHTML, original)
  dom.window.close()
})
