// The coordinate contract for plugin marks.
//
// A plugin measures ranges over the text it fetched with books.segments and
// sends those offsets back as mark ranges. The two halves only line up if the
// reader reports its position by counting characters exactly the same way.
// These tests pin that rule down against the real module the reader imports.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
const source = await readFile(
  new URL('../assets/foliate-js/src/character-offset.js', import.meta.url), 'utf8');
const {chapterTextWindow, characterOffsetOf} = await import(
  `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');

const dom = (html) => new JSDOM(html).window;

test('the offset equals the index of the character in the body text', () => {
  const {document: doc} = dom(
    '<body><div>正文甲</div><p>正文乙</p><div>◆ 角色甲 ◆</div></body>');
  const marker = doc.querySelectorAll('div')[1].firstChild;
  const offset = characterOffsetOf(doc.body, marker, 3);
  assert.equal(offset, '正文甲'.length + '正文乙'.length + 3);
  assert.equal(doc.body.textContent[offset], marker.textContent[3]);
});

test('inline markup and empty nodes do not shift the offset', () => {
  const {document: doc} = dom('<body><p><b>ab</b><!--c--><i></i>cd</p></body>');
  const cd = doc.querySelector('p').lastChild;
  const offset = characterOffsetOf(doc.body, cd, 1);
  assert.equal(offset, 3);
  assert.equal(doc.body.textContent[offset], 'd');
});

test('the splitting marker is reachable at its own offset', () => {
  // The case this API exists for: a perspective divider inside a chapter.
  const {document: doc} = dom('<body><p>前文</p><p>◆ 角色甲 ◆</p><p>后文</p></body>');
  const marker = doc.querySelectorAll('p')[1].firstChild;
  const offset = characterOffsetOf(doc.body, marker, 0);
  const text = doc.body.textContent;
  assert.equal(text.slice(offset, offset + 2), '◆ ');
  assert.equal(offset, 2);
});

test('an element start container is measurable, not null', () => {
  // The real-device failure: a page boundary can land on an element with a
  // child index, and a text-node walker never matches it. Every mark offset
  // came back null while these unit tests stayed green.
  const {document: doc} = dom(
    '<body><p>前言</p><p></p><p>◆ 角色甲 ◆</p></body>');
  const paragraphs = doc.querySelectorAll('p');
  const offset = characterOffsetOf(doc.body, paragraphs[1], 0);
  assert.equal(offset, '前言'.length);
});

test('an offset at the very start of the body is zero, not null', () => {
  const {document: doc} = dom('<body><p>text</p></body>');
  assert.equal(characterOffsetOf(doc.body, doc.body, 0), 0);
});

test('a range outside the body reports null rather than zero', () => {
  // Zero would claim the reader sits at the chapter start and put every mark on
  // the first paragraph instead of showing nothing.
  const {document: doc} = dom('<body><p>text</p></body>');
  const outside = doc.createTextNode('elsewhere');
  assert.equal(characterOffsetOf(doc.body, outside, 0), null);
});

test('a missing container or body reports null', () => {
  const {document: doc} = dom('<body><p>text</p></body>');
  assert.equal(characterOffsetOf(doc.body, null, 0), null);
  assert.equal(characterOffsetOf(null, doc.createTextNode('x'), 0), null);
});

test('a window reports the live offset inside its own text', () => {
  assert.deepEqual(chapterTextWindow('甲乙丙丁戊己', {
    from: 2, maxCharacters: 3, offset: 3,
  }), {text: '丙丁戊', offsetBase: 2, characterOffset: 1, truncated: true});
  for (const offset of [1, 5]) {
    assert.equal(chapterTextWindow('甲乙丙丁戊己', {
      from: 2, maxCharacters: 3, offset,
    }).characterOffset, null);
  }
});
