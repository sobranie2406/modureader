import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const source = await readFile(new URL('../assets/foliate-js/src/vertical-page-chrome.js', import.meta.url), 'utf8');
const { applyVerticalPageChrome } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
function renderer() {
  const attrs = new Map();
  return { style: {}, writingMode: 'vertical-rl',
    getAttribute: key => attrs.get(key), setAttribute: (key, value) => attrs.set(key, value) };
}
test('vertical page reserves physical gutters in both scroll and paginated modes', () => {
  const r = renderer();
  for (const flow of ['scrolled','paginated']) {
    r.setAttribute('flow', flow);
    assert.equal(applyVerticalPageChrome(r, {writingMode:'vertical-rl',
      verticalPageInsets:{top:42, right:44, bottom:46, left:44}}), true);
    assert.equal(r.style.padding, '42px 44px 46px 44px');
    assert.equal(r.getAttribute('top-margin'), '0px');
    assert.equal(r.getAttribute('flow'), flow);
  }
});
test('horizontal mode restores original margins and never inherits vertical padding', () => {
  const r = renderer();
  applyVerticalPageChrome(r,{writingMode:'vertical-rl',verticalPageInsets:{left:44}});
  assert.equal(applyVerticalPageChrome(r, {writingMode:'horizontal-tb',topMargin:90,bottomMargin:50}),false);
  assert.equal(r.style.padding, '0px');
  assert.equal(r.getAttribute('top-margin'),'90px');
  assert.equal(r.getAttribute('bottom-margin'),'50px');
});
test('auto follows the loaded chapter; headless rendering has no chrome', () => {
  const r = renderer();
  assert.equal(applyVerticalPageChrome(r,{writingMode:'auto',verticalPageInsets:{}}),true);
  r.writingMode='horizontal-tb';
  assert.equal(applyVerticalPageChrome(r,{writingMode:'auto',verticalPageInsets:{}}),false);
  r.writingMode='vertical-rl';
  assert.equal(applyVerticalPageChrome(r,{writingMode:'vertical-rl'}),false);
});
test('column rules follow the red-frame switch and never appear in horizontal/headless mode', () => {
  const r = renderer();
  const style = {writingMode: 'vertical-rl', verticalPageInsets: {}, verticalRedFrame: true};
  applyVerticalPageChrome(r, style);
  assert.equal(r.getAttribute('vertical-column-rules'), 'true');
  for (const override of [{verticalRedFrame: false}, {writingMode: 'horizontal-tb'}, {verticalPageInsets: null}]) {
    applyVerticalPageChrome(r, {...style, ...override});
    assert.equal(r.getAttribute('vertical-column-rules'), 'false');
  }
});

const rulesCode = await readFile(new URL('../assets/foliate-js/src/vertical-column-rules.js', import.meta.url), 'utf8');
const { columnSeparators } = await import(`data:text/javascript;base64,${Buffer.from(rulesCode).toString('base64')}`);
test('column rules use actual glyph gaps, merging mixed inline fragments', () => {
  assert.deepEqual(columnSeparators([
    {left:80,right:105}, {left:10,right:30}, {left:50,right:68},
    {left:13,right:29}, {left:49,right:66},
  ], 120), [39.5, 74]);
});
test('offscreen text and touching glyphs do not create spurious lines', () => {
  assert.deepEqual(columnSeparators([
    {left:-30,right:-10}, {left:10,right:30}, {left:29,right:51},
    {left:150,right:180}, {left:NaN,right:40},
  ], 100), []);
  assert.deepEqual(columnSeparators([], 100), []);
});
test('larger fonts/uneven paragraph spacing are not forced onto a fixed grid', () => {
  assert.deepEqual(columnSeparators([
    {left:10,right:40}, {left:70,right:100}, {left:150,right:195},
  ], 240), [55, 125]);
});
test('background is painted once across the renderer, not only inside its padded content', async () => {
  const paginator = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
  assert.match(paginator, /<div id="background" part="filter"><\/div>\s*<div id="top">/);
  assert.match(paginator, /:host \{ background-color: var\(--_background-color\); \}/);
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  assert.doesNotMatch(book, /documentElement\.style\.backgroundColor = 'grey'/);
});

test('web header/footer fonts, colors and opacity update without duplicate font loads', async () => {
  const {createRequire} = await import('node:module');
  const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT || '/private/tmp/modu-reader-regression'}/package.json`)('jsdom');
  const dom = new JSDOM('<body><div id="renderer"></div></body>');
  const r = dom.window.document.querySelector('#renderer');
  r.attachShadow({mode: 'open'});
  const faces = new Set();
  Object.defineProperty(r.ownerDocument, 'fonts', {value: faces});
  let loads = 0;
  const original = globalThis.FontFace;
  globalThis.FontFace = class {
    constructor(family, source) {this.family = family; this.source = source;}
    load() {loads++; return Promise.resolve(this);}
  };
  try {
    const data = {title: 'Chapter', remaining: '2 pages', progress: '1·3',
      headerFontSize: 12, footerFontSize: 14,
      headerColor: '#123456', footerColor: '#abcdef',
      headerOpacity: .3, footerOpacity: .8,
      headerFontUrl: 'http://127.0.0.1:1234/header.ttf',
      footerFontUrl: 'http://127.0.0.1:1234/footer.ttf'};
    const style = {writingMode:'vertical-rl', verticalPageInsets:{left:44,right:44,top:18,bottom:18}, verticalPageChrome:data};
    applyVerticalPageChrome(r, style);
    const labels = [...r.shadowRoot.querySelectorAll('div')].filter(e => e.style.writingMode);
    assert.equal(labels[0].style.fontFamily, 'modu-header-font, sans-serif');
    assert.equal(labels[1].style.fontFamily, 'modu-footer-font, sans-serif');
    assert.equal(labels[0].style.opacity, '0.3');
    assert.equal(labels[2].style.opacity, '0.8');
    assert.equal(labels[0].style.color, 'rgb(18, 52, 86)');
    assert.equal(labels[1].style.color, 'rgb(171, 205, 239)');
    applyVerticalPageChrome(r, style);
    assert.equal(loads, 2);
    assert.equal(faces.size, 2);
    applyVerticalPageChrome(r, {...style, verticalPageChrome:{...data, headerFontUrl:'', headerFont:'system', headerOpacity:0}});
    assert.equal(labels[0].style.fontFamily, 'sans-serif');
    assert.equal(labels[0].style.opacity, '0');
    assert.equal(faces.size, 1);
    applyVerticalPageChrome(r, {writingMode:'horizontal-tb'});
    assert.equal(faces.size, 0);
  } finally {
    globalThis.FontFace = original;
    dom.window.close();
  }
});

test('reader-managed vertical prose handles EPUB blank columns without moving text or hiding targets', async () => {
  const {prepareVerticalRuledProse} = await import(`data:text/javascript;base64,${Buffer.from(rulesCode).toString('base64')}`);
  const {createRequire} = await import('node:module');
  const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const dom = new JSDOM('<body><section epub:type="chapter"><div class="wrap"><p>前文</p><p class="blank"><span>　</span><br></p><p>甲<br>  <br>乙<br>丙</p><p id="target"><br></p><p>尾段</p></div><figure><p>圖說</p></figure><div class="verse"><p>詩<br><br>句</p></div></section></body>');
  const doc = dom.window.document;
  const text = doc.querySelector('.wrap p').firstChild;
  prepareVerticalRuledProse(doc, '');
  assert.equal(doc.querySelector('[data-modu-ruled-prose]'), null);
  prepareVerticalRuledProse(doc, '--modu-ruled-margin');
  assert.ok(doc.querySelector('.wrap[data-modu-ruled-prose]'));
  assert.ok(doc.querySelector('.blank[data-modu-ruled-spacer]'));
  assert.equal(doc.querySelectorAll('br[data-modu-ruled-spacer]').length, 1);
  assert.equal(doc.querySelectorAll('figure [data-modu-ruled-prose],.verse [data-modu-ruled-spacer],#target[data-modu-ruled-spacer]').length, 0);
  assert.equal(doc.querySelector('.wrap p').firstChild, text);
  doc.querySelector('.blank').textContent = '新增的正文';
  prepareVerticalRuledProse(doc, '--modu-ruled-margin');
  assert.equal(doc.querySelector('.blank[data-modu-ruled-spacer]'), null);
  dom.window.close();
});

test('optional blank paragraph handling keeps text, anchors and intentional single breaks', async () => {
  const {prepareVerticalRuledProse} = await import(`data:text/javascript;base64,${Buffer.from(rulesCode).toString('base64')}`);
  const {createRequire} = await import('node:module');
  const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const dom = new JSDOM('<body>甲<br/> <!-- --> <br/>　　乙<p>　</p><p><br/></p><p id="anchor"> </p><p><img/></p><pre>甲<br/><br/>乙</pre></body>');
  const doc = dom.window.document, source = doc.body.lastChild;
  prepareVerticalRuledProse(doc, '');
  assert.equal(doc.querySelectorAll('[data-modu-blank-paragraph]').length, 0);
  prepareVerticalRuledProse(doc, '[data-modu-blank-paragraph]');
  assert.deepEqual([...doc.querySelectorAll('[data-modu-blank-paragraph]')].map(el => el.localName), ['br','p','p']);
  assert.equal(doc.body.querySelector('br').hasAttribute('data-modu-blank-paragraph'), false);
  assert.ok(doc.body.textContent.includes('　　乙'));
  assert.equal(doc.body.lastChild, source);
  dom.window.close();
});

test('blank blocks collapse after headings and paragraphs in both writing directions', async () => {
  const {prepareVerticalRuledProse} = await import(`data:text/javascript;base64,${Buffer.from(rulesCode).toString('base64')}`);
  const {createRequire} = await import('node:module');
  const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const attr = 'data-modu-blank-paragraph';
  const style = '[data-modu-blank-paragraph] { display: none !important; }';
  for (const writingMode of ['horizontal-tb', 'vertical-rl']) {
    const blocks = ['p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'].map(tag =>
      `<section><${tag}>章題</${tag}><br/>　<!-- --> <span>&#160;</span><br />　　彈指通神<br /> <br/>老門子<br/>高翔</section>`).join('');
    const dom = new JSDOM(`<!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml">
      <head><style>body { writing-mode: ${writingMode}; }</style></head><body>
      ${blocks}<p class="blank"><br /><br /></p><div class="blank">&#160;　</div>
      <div class="blank"><p>　</p><div><br/></div></div>
      <div class="ornament"></div><div><span id="target">　</span></div>
      <div><img src="plate.jpg" alt="插圖"/></div><div class="stanza">甲<br/><br/>乙</div>
      </body></html>`, {contentType: 'application/xhtml+xml'});
    const {document: doc} = dom.window;
    const original = doc.body.textContent;
    prepareVerticalRuledProse(doc, '');
    assert.equal(doc.querySelectorAll(`[${attr}]`).length, 0);

    prepareVerticalRuledProse(doc, style);
    const sheet = doc.querySelector('style');
    const before = sheet.textContent;
    sheet.textContent += style;
    for (const section of doc.querySelectorAll('section')) {
      const breaks = [...section.querySelectorAll('br')];
      assert.deepEqual(breaks.map(br => br.hasAttribute(attr)), [true, true, false, true, false]);
    }
    for (const block of doc.querySelectorAll('.blank')) {
      assert.equal(dom.window.getComputedStyle(block).display, 'none');
    }
    assert.equal(doc.querySelectorAll(`.ornament[${attr}], .stanza [${attr}], div:has(> #target)[${attr}], div:has(> img)[${attr}]`).length, 0);
    assert.equal(doc.body.textContent, original);

    // Restoring the publisher spacing only removes the reader CSS.
    sheet.textContent = before;
    prepareVerticalRuledProse(doc, '');
    assert.notEqual(dom.window.getComputedStyle(doc.querySelector('.blank')).display, 'none');
    doc.querySelector('.blank').textContent = '重新加入正文';
    prepareVerticalRuledProse(doc, style);
    assert.equal(doc.querySelector('.blank').hasAttribute(attr), false);
    dom.window.close();
  }
});
