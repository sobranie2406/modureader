import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
const require = createRequire((process.env.MODU_JSDOM_ROOT ?? '/private/tmp/modu-reader-regression') + '/package.json')
const { JSDOM } = require('jsdom')
const code = await readFile(new URL('../assets/foliate-js/src/chapter-word-count.js', import.meta.url))
const { chapterCounter } = await import('data:text/javascript;base64,' + code.toString('base64'))

function fixture(hrefs, pages) {
  const loads = []
  const count = chapterCounter({
    book: {
      toc: [{ subitems: hrefs.map(href => ({ href })) }],
      sections: pages.map((html, i) => ({
        createDocument() {
          loads.push(i)
          return new JSDOM(html).window.document
        }
      }))
    },
    resolveNavigation(href) {
      const [index, id] = href.split('#')
      return { index: Number(index), anchor: doc => doc.getElementById(id) }
    }
  })
  return { loads, count }
}

test('lazy TOC counts respect fragments, inline markup, hidden text and section spans', async () => {
  const { count, loads } = fixture(['0#a', '0#b', '2'], [
    '<p>preface</p><h1 id="a">第一章</h1><p>中A<b>BC</b>文！</p><p hidden>skip</p><script>skip</script><p id="b">Word</p><p>two</p>',
    '<p>下一页</p>', '<img src="x">'
  ])
  assert.deepEqual(loads, [])
  assert.equal(await count('0#a'), 6)
  assert.equal(await count('0#a'), 6)
  assert.deepEqual(loads, [0])
  assert.equal(await count('0#b'), 5)
  assert.deepEqual(loads, [0, 1])
  assert.equal(await count('2'), null)
})

test('stop at a fragment in a later section and omit unavailable counts', async () => {
  const { count } = fixture(['0', '1#part'], ['<p>one</p>', '<p>two</p><p id="part">三</p>'])
  assert.equal(await count('0'), 2)
  assert.equal(await count('1#part'), 1)
  assert.equal(await count('1#missing'), null)
  assert.equal(await count('invalid'), null)
})
