import test from 'node:test'
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { EPUB } from '../assets/foliate-js/src/epub.js'

const require = createRequire(process.env.MODU_JSDOM_ROOT
    ? `${process.env.MODU_JSDOM_ROOT}/package.json`
    : new URL('../build/js-tests/package.json', import.meta.url))
const { JSDOM } = require('jsdom')
const dom = new JSDOM('')
globalThis.window = dom.window
globalThis.DOMParser = dom.window.DOMParser
globalThis.Node = dom.window.Node
globalThis.NodeFilter = dom.window.NodeFilter
const html = body => `<html xmlns="http://www.w3.org/1999/xhtml"><body>${body}</body></html>`
function fixture({ lang = 'en-US', nav = '', ncx = '', body = '', options = {} }) {
    const files = {
        'META-INF/container.xml': '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
        'book.opf': `<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Fixture</dc:title><dc:language>${lang}</dc:language></metadata>
          <manifest><item id="ch" href="ch.xhtml" media-type="application/xhtml+xml"/>
          <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
          <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest>
          <spine toc="ncx"><itemref idref="ch"/></spine></package>`,
        'ch.xhtml': html(body),
        'nav.xhtml': html(`<nav xmlns:epub="http://www.idpf.org/2007/ops" epub:type="toc"><ol>${nav}</ol></nav>`),
        'toc.ncx': `<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>${ncx}</navMap></ncx>`,
    }
    return new EPUB({ loadText: async path => files[path], getSize: path => files[path]?.length ?? 0 }).init(options)
}
const nav = '<li><span>Part One</span><ol><li><a href="ch.xhtml#c">Editorial title</a></li></ol></li>'
const body = '<h1 id="c">Chapter 7: Stratification</h1><p>Body</p><h2>CHAPTER VIII — Gender</h2><p>Chapter Nine: Race</p><p>Chapter ten describes the past.</p><h2>第一章 中文</h2>'
test('EPUB import detects a regional language tag, or samples original text', async () => {
    const options = { importing: true, inspect: true }
    for (const [lang, text, expected] of [['en-US', '中文', 'en'], ['zh-Hant', 'Chapter 1', 'zh'], ['', '这是缺少语种元数据的中文书籍，应该正确识别中文章节。', 'zh'], ['', 'This is a book without a language tag. '.repeat(4), 'en']]) {
        const book = await fixture({lang, body: '<p>' + text + '</p>', options})
        assert.equal(book.metadata.epubTocLanguage, expected)
        assert.deepEqual(book.toc, [])
    }
})
test('original navigation keeps non-link group and linked children', async () => {
    const book = await fixture({body, nav})
    assert.equal(book.toc[0].href, '')
    assert.equal(book.toc[0].label, 'Part One')
    assert.equal(book.toc[0].subitems[0].href, 'ch.xhtml#c')
})
test('broken navigation falls back to NCX first', async () => {
    const book = await fixture({body, nav:'<li><a href="not-in-book.xhtml">Bad</a></li>',
        ncx:'<navPoint><navLabel><text>From NCX</text></navLabel><content src="ch.xhtml"/></navPoint>'})
    assert.equal(book.toc[0].label, 'From NCX')
})
test('missing navigation uses English headings and can jump within one XHTML', async () => {
    const book = await fixture({body})
    assert.deepEqual(book.toc.map(x => x.label), ['Chapter 7: Stratification','CHAPTER VIII — Gender','Chapter Nine: Race'])
    const doc = await book.sections[0].createDocument()
    for (const {label,href} of book.toc) {
        assert.equal(book.resolveHref(href).anchor(doc).textContent,label)
        assert.equal(book.getTOCFragment(doc,href.split('#')[1]).textContent,label)
    }
})
test('manual modes override language or restore original without rewriting EPUB', async () => {
    const book = await fixture({body, nav, options:{mode:'zh',language:'en'}})
    assert.deepEqual(book.toc.map(x => x.label), ['第一章 中文'])
    assert.equal((await fixture({body,nav,lang:'zh',options:{mode:'en'}})).toc.length,3)
    assert.deepEqual((await fixture({body,options:{mode:'original'}})).toc,[])
    assert.equal((await fixture({body:'<p>No headings</p>', nav,options:{mode:'zh'}})).toc[0].label, 'Part One')
})

test('ignore inline contents and hidden headings, retain unnumbered section titles', async () => {
    const book = await fixture({body:'<nav><p>Chapter 1: Inside nav</p></nav><h1 hidden="">Chapter 2: Hidden</h1><h2>Economics today</h2>'})
    assert.deepEqual(book.toc.map(x => x.label), ['Economics today'])
})
test('Chinese rules match traditional, simplified and full-width numbering', async () => {
    const book = await fixture({lang:'zh-CN',body:'<p>第十二章 春</p><p>第３節 風</p><h1>Chapter One</h1>'})
    assert.deepEqual(book.toc.map(x => x.label), ['第十二章 春', '第３節 風'])
})
