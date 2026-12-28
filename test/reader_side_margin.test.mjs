import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';

const source = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
const method = source.slice(source.indexOf('  #beforeRender('), source.indexOf('\n  render() {'))
  .replaceAll('this.#', 'this.').replace('#beforeRender(', 'layout(')
  .replace('#measureLayout(', 'measureLayout(');
const Harness = runInNewContext(`class Harness {
  constructor(width, height) {
    this.width = width; this.height = height;
    this.attrs = {flow: 'scrolled', gap: '6%', 'column-threshold': '720px',
      'max-inline-size': '720px', 'max-column-count': '1',
      'top-margin': '20px', 'bottom-margin': '20px'};
    this.container = {style: {}, getBoundingClientRect: () => ({width: this.width, height: this.height})};
    this.top = {style: {setProperty(key, value) {this[key] = value}}, classList: {toggle() {}},
      getPropertyValue: key => this.attrs[key.replace('--_', '')]};
  }
  applyBackground() {}
  getAttribute(key) {return this.attrs[key]}
  hasAttribute(key) {return key in this.attrs}
  setAttribute(key, value) {this.attrs[key] = value}
  ${method}
}; Harness`, {getComputedStyle: el => el,
  makeMarginals: count => Array.from({length: count}, () => ({children: [{}]}))});

for (const width of [390, 800, 1280, 1920]) {
  test(`scrolled body uses the available ${width}px viewport, including small margin changes`, () => {
    const reader = new Harness(width, 900);
    let previous = Infinity;
    for (const percent of [0, 1, 2, 6, 10, 20]) {
      reader.attrs.gap = `${percent}%`;
      const layout = reader.layout({vertical: false, rtl: false});
      assert.ok(Math.abs(layout.columnWidth + layout.gap * 2 - width) < 1e-8,
        `margin ${percent}: no extra auto-centered whitespace`);
      assert.ok(layout.columnWidth < previous, 'every slider step changes the body width');
      assert.ok(layout.columnWidth > 0);
      previous = layout.columnWidth;
    }
  });
}

test('a continuous cover and the following text share one viewport and margin', () => {
  const reader = new Harness(390, 845);
  reader.continuous = {current: {view: {standaloneCover: true}}};
  let fullscreen;
  reader.top.classList.toggle = (name, value) => { if (name === 'standalone-cover') fullscreen = value; };
  for (const standaloneCover of [true, false, true]) {
    reader.view = reader.continuous.current.view = {standaloneCover};
    reader.layout({vertical:false, rtl:false});
    assert.equal(fullscreen, false);
    assert.equal(reader.margin, 20);
  }
});
test('rotation recomputes scrolled width; column threshold cannot cap horizontal scrolling', () => {
  const reader = new Harness(800, 1280);
  const portrait = reader.layout({vertical: false, rtl: false});
  reader.width = 1280; reader.height = 800;
  const landscape = reader.layout({vertical: false, rtl: true});
  assert.ok(landscape.columnWidth > portrait.columnWidth);
  reader.attrs['column-threshold'] = '400px';
  assert.equal(reader.layout({vertical: false, rtl: true}).columnWidth, landscape.columnWidth);
  reader.width = 800; reader.height = 1280;
  assert.equal(reader.layout({vertical: false, rtl: false}).columnWidth, portrait.columnWidth);
});

test('desktop scrolling margins remain adjustable without the mobile image-fit path', () => {
  for (const width of [1024, 1440, 2560]) {
    for (const continuous of [false, true]) {
      const reader = new Harness(width, 900);
      Object.assign(reader.attrs, {
        'desktop-page-input': 'true', 'mobile-touch-paging': 'false',
        'mobile-image-fit': 'false', 'continuous-scroll': String(continuous),
      });
      for (const percent of [0, 2, 6, 20]) {
        reader.attrs.gap = `${percent}%`;
        const layout = reader.layout({vertical: false, rtl: false});
        assert.ok(Math.abs(layout.columnWidth + 2 * layout.gap - width) < 1e-8);
        assert.equal(layout.mobileImageFit, false);
        assert.equal(layout.width, width);
        assert.equal(layout.height, 900, 'line fitting receives the viewport on desktop too');
        assert.equal(reader.container.style.overflowY, 'auto',
          'desktop page input must not disable scrolling');
      }
    }
  }
});

test('paginated single, double and automatic columns keep their existing sizing', () => {
  const reader = new Harness(1600, 900);
  reader.attrs.flow = 'paginated';
  for (const columns of [0, 1, 2]) {
    reader.attrs['max-column-count'] = `${columns}`;
    const layout = reader.layout({vertical: false, rtl: false});
    assert.equal(layout.columnWidth, 1600 / (columns || 2) - layout.gap);
  }
});

test('vertical scrolling and footnote sizing keep their independent width policy', () => {
  const reader = new Harness(1280, 800);
  assert.equal(reader.layout({vertical: true, rtl: false}).columnWidth, 720);
  reader.attrs.footnote = '';
  for (const vertical of [false, true]) {
    assert.equal(reader.layout({vertical, rtl: false}).columnWidth, 720);
  }
});

test('scrolled view applies the calculated width to the body, not an additional fixed limit', () => {
  const fittedHeights=[];
  const method = source.slice(source.indexOf('  scrolled({'), source.indexOf('\n  columnize('))
    .replaceAll('this.#', 'this.');
  const View = runInNewContext(`class View {
    vertical = false; document = {documentElement: {}, body: {}};
    setImageSize() {} expand() {} ${method}
  }; View`, {setStylesImportant: (element, styles) => Object.assign(element, styles),
    prepareEnglishHyphenation() {},
    fitTextLineSpacing: (_,height) => fittedHeights.push(height)});
  const reader = new Harness(1280, 800);
  const view = new View();
  for (const percent of [0, 6, 20, 0]) {
    reader.attrs.gap = `${percent}%`;
    const layout = reader.layout({vertical: false, rtl: false});
    view.scrolled(layout);
    assert.equal(view.document.body['max-width'], `${layout.columnWidth}px`);
    assert.equal(view.document.documentElement.padding, `0 ${layout.gap}px`);
    assert.equal(fittedHeights.at(-1),800);
  }
});

test('legacy container-query fallback follows rotation and vertical writing', () => {
  const reader = new Harness(600,900);
  const value = () => reader.top.style['--_max-column-count-spread'];
  reader.layout({vertical:false,rtl:false});
  assert.equal(value(),'var(--_max-column-count-portrait)');
  reader.width=900;reader.height=600;
  reader.layout({vertical:false,rtl:false});
  assert.equal(value(),'var(--_max-column-count)');
  reader.layout({vertical:true,rtl:true});
  assert.equal(value(),'var(--_max-column-count-portrait)');
});

test('4K paginated reader recomputes automatic columns on resize and respects explicit columns', () => {
  const reader = new Harness(3840, 2160);
  reader.attrs.flow = 'paginated';
  for (const count of [0, 1, 2]) {
    reader.attrs['max-column-count'] = String(count);
    for (const width of [3840, 2560, 1920, 1536, 1280, 720, 719.5, 721, 1920]) {
      reader.width = width;
      const layout = reader.layout({vertical: false, rtl: false});
      assert.equal(layout.divisor, count || (width > 720 ? 2 : 1));
      assert.equal(reader.heads.length, layout.divisor);
    }
  }
});
