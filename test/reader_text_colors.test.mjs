import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';

const {JSDOM} = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
const source = await readFile(new URL('../assets/foliate-js/src/reader-text-colors.js', import.meta.url));
const {captureTextColors, updateTextColors} = await import(`data:text/javascript;base64,${source.toString('base64')}`);

test('EPUB dialogue keeps its own colors without recoloring ordinary prose or links', t => {
  // JSDOM needs an explicit rule for the legacy HTML color presentation hint.
  const dom = new JSDOM(`<style>
    body {color:#21395a} p {color:#000!important}
    font[color="#8B0000"] {color:#8B0000} .speaker {color:#00509E}
    </style><span class="layout">intro</span>
    <p><font color="#8B0000">A</font><span class="speaker">B</span>
    <span style="color:#8B0000">C</span><span style="color:#232425">D</span>
    <a href="#"><span class="speaker">link</span></a></p>
    <h2><span class="speaker">title</span></h2><p style="color:#6A5ACD">E</p>`);
  t.after(() => dom.window.close());
  const doc = dom.window.document;
  const before = doc.body.textContent;
  captureTextColors(doc);
  const marked = [...doc.querySelectorAll('[data-modu-ink]')];
  assert.deepEqual(marked.map(el => el.textContent), ['A', 'B', 'C', 'E']);
  assert.deepEqual(marked.map(el => el.style.getPropertyValue('--modu-book-ink')),
    [0, 1, 0, 2].map(i => `var(--modu-ink-${i})`));
  assert.equal(doc.body.textContent, before);
});

test('theme changes adjust contrast from original colors without rescanning the chapter', t => {
  const dom = new JSDOM('<p><span style="color:#8b0000">A</span><span style="color:#00509e">B</span></p>');
  t.after(() => dom.window.close());
  const doc = dom.window.document;
  const palette = () => [0, 1].map(i => doc.documentElement.style.getPropertyValue(`--modu-ink-${i}`));
  captureTextColors(doc);
  dom.window.getComputedStyle = () => assert.fail('unexpected style read');
  captureTextColors(doc);
  updateTextColors(doc, '#161616ff');
  const [red, blue] = palette();
  assert.notEqual(red, blue);
  for (const ink of [red, blue]) {
    const [r, g, b] = ink.match(/\d+/g).map(n => ((Number(n) / 255 + 0.055) / 1.055) ** 2.4);
    const paper = ((22 / 255 + 0.055) / 1.055) ** 2.4;
    assert.ok((0.2126*r + 0.7152*g + 0.0722*b + 0.05) / (paper + 0.05) >= 4.5);
  }
  updateTextColors(doc, '#fefefe');
  assert.deepEqual(palette(), ['rgb(139, 0, 0)', 'rgb(0, 80, 158)']);
});
