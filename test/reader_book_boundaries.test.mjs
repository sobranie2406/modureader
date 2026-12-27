import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
const source = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
const lineSource = await readFile(new URL('../assets/foliate-js/src/text-page-layout.js', import.meta.url), 'utf8');
const {lineAlignedOffset} = await import(`data:text/javascript;base64,${Buffer.from(lineSource).toString('base64')}`);
const between = (a, b) => source.slice(source.indexOf(a), source.indexOf(b));
const motion = {reduce: false};
const frames = new Map();
let now = 0, nextFrame = 0, capture;
const viewport = {scale: 1};
const advanceFrames = elapsed => {
  now += elapsed;
  const pending = [...frames.values()];
  frames.clear();
  for (const frame of pending) frame(now);
};
// Execute the production navigation methods with deterministic layout metrics.
const Renderer = runInNewContext(`class Renderer {
  #view = {layoutRevision: 0, element:{style:{transform:''}}};
  #locked = false; #index = 0; #rtl = false; #vertical = false; #pageCurl;
  #lastNavigation; #navigationWaiters = new Set();
  #continuous; #continuousDisabled = false; #ensureContinuous() {}
  #lineSettleTimer; #needsLineSettle=false; #scrollPointerDown=false; #destroyed=false; #preparingView=false;
  #settledAt; #scrollDirection=1; #margin=0;
  #ignoreNativeScroll = false; #justAnchored = false; #isSnapping = false; #touchState;
  #container = { scrollLeft: 600, scrollTop: 0, style: {},
    getBoundingClientRect: () => ({
      left: 30, top: 55, right: 30 + this.size, bottom: 855, width: this.size, height: 800
    }) };
  #top = {
    getBoundingClientRect: () => ({left: 10, top: 15}),
    append: node => (node.className === 'page-curl-canvas' ? this.curls : this.folds).push(node),
  };
  #sectionCache = { load: async index => index, setCurrent() {} };
  #styles = []; size = 600; viewSize = 3000; scrolled = false;
  sections = [{}]; visits = []; relocations = 0;
  set index(n) { this.#index = n } get index() { return this.#index }
  set rtl(value) {this.#rtl = value}
  set vertical(value) {this.#vertical = value}
  get scrollProp() {return this.pageAxis ?? (this.scrolled && !this.#vertical ? 'scrollTop' : 'scrollLeft')}
  get start() {return Math.abs(this.#container[this.scrollProp])}
  set start(n) {this.#container[this.scrollProp] = (this.#rtl || this.#vertical ? -1 : 1) * n}
  get end() {return this.start + this.size}
  get pages() {return Math.round(this.viewSize / this.size)}
  get page() {return Math.floor((this.start + this.end) / 2 / this.size)}
  get locked() {return this.#locked}
  get signedOffset() {return this.#container[this.scrollProp]}
  watchScrollWrites() {
    const prop = this.scrollProp;
    let value = this.#container[prop];
    const writes = [];
    Object.defineProperty(this.#container, prop, {
      get: () => value,
      set: offset => {writes.push(offset); value = offset;},
    });
    return writes;
  }
  animated = false;
  pageCurl = false;
  get capturePageCurl() {return getCapture()}
  hasAttribute(name) {
    return name === 'animated' ? this.animated : name === 'page-curl' && this.pageCurl;
  }
  folds = [];
  curls = [];
  crops = [];
  ownerDocument = {defaultView:{innerWidth:800,innerHeight:900}, createElement: () => ({
    style: {}, attrs: {},
    setAttribute(key, value) { this.attrs[key] = value },
    getContext: () => ({drawImage: (...args) => this.crops.push(args.slice(1))}),
    animate(frames, options) {
      this.frames = frames;
      this.duration = options.duration;
      return {cancel() {}};
    },
    remove() { this.removed = true },
  })};
  set spread(value) {this.#view.isSpread = value}
  get activeTransform() {return this.#view.element?.style?.transform}
  set animationElement(value) {this.#view.element = value}
  relayout(page, viewSize = this.viewSize) {
    this.#view.layoutRevision++;
    this.viewSize = viewSize;
    this.start = page * this.size;
  }
  destroy() {this.#destroyed = true}
  percent = null;
  getAttribute(name) {return name === 'reader-platform' ? this.platform : this.percent}
  scrollPageTarget(target) {return target}
  #afterScroll() {this.relocations++}
  setStyles() {} dispatchEvent() {}
  async #display(target) {
    const {index, anchor} = await target; this.#index = index; this.visits.push(index);
    this.start = this.scrolled ? (anchor?.() ? this.viewSize - this.size : 0)
      : (anchor?.() ? this.pages - 2 : 1) * this.size;
  }
  offset(n) {return this.#scrollTo(n, 'anchor')}
  navigateToOffset(n, chapterChanged) {return this.#scrollTo(n, 'navigation', {chapterChanged})}
  pageTo(n) {return this.#scrollToPage(n, 'page')}
  drag(state, dx) {this.#updatePageCurlDrag(state, dx)}
  endDrag(state, direction) {this.#endPageCurlDrag(state, direction)}
  go(index) {return this.#goTo({index, anchor: () => 0})}
  ${between('  snap(vx, vy, touchState)', '  #onTouchStart(e)')}
  ${between('  #canPageCurl()', '  async #scrollTo(offset,')}
  ${between('  async #scrollTo(offset,', '  async scrollToAnchor(')}
  ${between('  #canGoToIndex(index)', '  #styleDocument(')}
  ${between('  async #goTo({', '  async goTo(target)')}
  ${between('  #unlockNavigation()', '  retryNavigation()')}
  ${between('  #scrollPrev(distance)', '  prevSection()')}
}; Renderer`, {wait: async () => {}, easeOutSine: x => x, CustomEvent: class {},
  animate: async (a,b,duration,ease,render) => render(b),
  lerp: (a, b, fraction) => a + (b - a) * fraction,
  Animation: class {get finished() {return Promise.resolve()}},
  matchMedia: () => ({matches: motion.reduce}),
  visualViewport: viewport,
  getCapture: () => capture,
  Image: class {naturalWidth = 1600; naturalHeight = 1800; async decode() {}},
  createPageCurl: (canvas, image, spread) => {
    canvas.spread = spread;
    canvas.frames = [];
    return {
      draw(progress, fromRight, originY) {
        canvas.frames.push([progress, fromRight, originY]);
        return true;
      },
      dispose() {canvas.disposed = true},
    };
  },
  performance: {now: () => now},
  requestAnimationFrame: fn => {
    frames.set(++nextFrame, fn);
    return nextFrame;
  },
  cancelAnimationFrame: id => frames.delete(id),
  console, Promise, Math, Number, setTimeout, clearTimeout, lineAlignedOffset});

test('an unchanged Linux chapter offset is invalidated once and restored in either direction', async () => {
  for (const rtl of [false, true]) {
    const reader = new Renderer();
    reader.platform = 'linux';
    reader.rtl = rtl;
    reader.start = 600;
    const offset = reader.signedOffset;
    const writes = reader.watchScrollWrites();
    await reader.navigateToOffset(offset, true);
    assert.deepEqual(Array.from(writes), [offset - Math.sign(offset), offset]);
    assert.equal(reader.signedOffset, offset);
    assert.equal(reader.relocations, 1);
  }
});

test('other platforms, same-chapter jumps and scroll mode skip the Linux chapter repaint', async () => {
  for (const [platform, chapterChanged, scrolled] of [
    ['macos', true, false], ['linux', false, false], ['linux', true, true],
  ]) {
    const reader = new Renderer();
    reader.platform = platform;
    reader.scrolled = scrolled;
    reader.start = 600;
    const writes = reader.watchScrollWrites();
    await reader.navigateToOffset(600, chapterChanged);
    assert.deepEqual(Array.from(writes), []);
    assert.equal(reader.relocations, 1);
  }
  const reader = new Renderer();
  reader.platform = 'linux';
  const writes = reader.watchScrollWrites();
  await reader.navigateToOffset(1200, true);
  assert.deepEqual(Array.from(writes), [1200]);
  assert.equal(reader.relocations, 1);
});

test('single-section books stop on the last real page, including repeated clicks/keys', async () => {
  for (const rtl of [false, true]) {
    const r = new Renderer(); r.rtl = rtl; r.start = 1200;
    await r.next(); assert.equal(r.page, 3);
    const count = r.relocations;
    for (let i = 0; i < 20; i++) await r.next();
    assert.equal(r.page, 3); assert.equal(r.relocations, count);
    assert.equal(r.visits.length, 0); assert.equal(r.locked, false);
    await r.prev(); assert.equal(r.page, 2);
    await r.prev(); await r.prev(); assert.equal(r.page, 1);
  }
});

test('compositor turns commit once after completion, preserve RTL and cancel without moving',async()=>{
  for(const rtl of [false,true])for(const cancelled of [false,true]){
    const r=new Renderer();r.rtl=rtl;r.animated=true;r.start=600;
    let resolve,reject,frames,cancelCount=0;
    r.animationElement={animate(keyframes,options){
      frames=keyframes;assert.equal(options.fill,'forwards');
      return {finished:new Promise((a,b)=>{resolve=a;reject=b}),cancel(){cancelCount++}};
    }};
    const pending=r.next();
    assert.equal(r.start,600,'no scroll writes while the layer is animating');
    assert.equal(frames[1].transform,`translate3d(${rtl?600:-600}px,0,0)`);
    if(cancelled)reject(Object.assign(new Error('cancelled'),{name:'AbortError'}));else resolve();
    await pending;
    assert.equal(r.start,cancelled?600:1200);
    assert.equal(r.relocations,cancelled?0:1);
    assert.equal(cancelCount,1);
    assert.equal(r.locked,false);
  }
});

test('an animated page turn interrupted by translation layout continues from the re-anchored page', async () => {
  for (const direction of ['next', 'prev']) {
    const reader = new Renderer();
    reader.animated = true;
    reader.start = 1200;
    let rejectAnimation;
    reader.animationElement = {animate() {
      return {finished: new Promise((_, reject) => { rejectAnimation = reject; }), cancel() {}};
    }};
    const turning = reader[direction]();
    reader.relayout(3, 5400);
    rejectAnimation(Object.assign(new Error('Relayout canceled animation'), {name: 'AbortError'}));
    await turning;
    assert.equal(reader.page, direction === 'next' ? 4 : 2);
    assert.equal(reader.relocations, 1);
    assert.equal(reader.locked, false);
  }
});

test('interrupted turns use the new chapter boundary and cannot navigate a destroyed view', async () => {
  for (const ending of ['reflow', 'shrunk', 'canceled', 'destroyed']) {
    const reader = new Renderer();
    reader.animated = true;
    reader.sections = [{}, {}];
    reader.start = 1200;
    let rejectAnimation;
    reader.animationElement = {animate() {
      return {finished: new Promise((_, reject) => { rejectAnimation = reject; }), cancel() {}};
    }};
    const turning = reader.next();
    if (ending === 'reflow' || ending === 'destroyed') reader.relayout(3, 5400);
    if (ending === 'shrunk') reader.relayout(2, 2400);
    if (ending === 'destroyed') reader.destroy();
    rejectAnimation(Object.assign(new Error('Canceled animation'), {name: 'AbortError'}));
    await turning;
    if (ending === 'shrunk') {
      assert.equal(reader.index, 1);
      assert.equal(reader.page, 1);
      assert.deepEqual(Array.from(reader.visits), [1]);
    } else {
      assert.equal(reader.index, 0);
      assert.equal(reader.page, ending === 'reflow' ? 4 : ending === 'destroyed' ? 3 : 2);
      assert.equal(reader.relocations, ending === 'reflow' ? 1 : 0);
      assert.deepEqual(Array.from(reader.visits), []);
    }
    assert.equal(reader.locked, false);
  }
});

test('a missing WebView animation finish cannot lock this or the next turn', async () => {
  const reader = new Renderer();
  reader.animated = true;
  let finish, cancelled = 0;
  reader.animationElement = {animate() {
    return {finished: new Promise(resolve => {finish = resolve}), cancel() {cancelled++}};
  }};
  const turn = reader.next();
  await new Promise(resolve => setTimeout(resolve, 800));
  assert.equal(reader.locked, false);
  await turn;
  assert.equal(reader.page, 2);
  assert.equal(cancelled, 1);
  reader.animated = false;
  await reader.prev();
  finish();
  await Promise.resolve();
  assert.equal(reader.page, 1);
  assert.equal(reader.relocations, 2);
});

test('disabled motion and unsupported compositor retain direct/fallback page turns',async()=>{
  for(const animated of [false,true]){
    const r=new Renderer();r.animated=animated;
    await r.next();assert.equal(r.start,1200);assert.equal(r.relocations,1);
  }
});

test('horizontal page folds follow the physical direction and clean up on finish or cancel', async () => {
  for (const rtl of [false, true]) for (const cancelled of [false, true]) {
    const reader = new Renderer();
    reader.rtl = rtl;
    reader.vertical = rtl; // Vertical writing also moves horizontally in paginated mode.
    reader.animated = reader.pageCurl = true;
    reader.start = 600;
    let resolve, reject;
    reader.animationElement = {animate() {
      return {finished: new Promise((done, fail) => { resolve = done; reject = fail; }), cancel() {}};
    }};
    const pending = reader.next();
    const [fold] = reader.folds;
    assert.equal(fold.attrs['aria-hidden'], 'true');
    assert.equal(fold.style.top, '40px');
    assert.equal(fold.style.height, '800px');
    assert.equal(fold.duration, 250);
    assert.match(fold.frames[0].transform, rtl ? /\(20px,.*scaleX\(-/ : /\(620px,.*scaleX\(0/);
    assert.match(fold.frames.at(-1).transform, rtl ? /\(620px,.*scaleX\(-/ : /\(20px,.*scaleX\(0/);
    assert.equal(reader.start, 600);
    assert.equal(fold.removed, undefined);
    if (cancelled) reject(Object.assign(new Error('Canceled animation'), {name: 'AbortError'}));
    else resolve();
    await pending;
    assert.equal(fold.removed, true);
    assert.equal(reader.start, cancelled ? 600 : 1200);
    assert.equal(reader.relocations, cancelled ? 0 : 1);
    assert.equal(reader.locked, false);
  }
});

test('the fold is omitted when disabled, reduced, unsupported, scrolling or physically vertical', async () => {
  for (const opts of [
    {pageCurl: false},
    {animated: false},
    {reduced: true},
    {animationElement: undefined},
    {scrolled: true},
    {scrolled: true, vertical: true, rtl: true},
    {pageAxis: 'scrollTop'},
  ]) {
    const reader = new Renderer();
    reader.pageCurl = reader.animated = true;
    reader.animationElement = {animate() {return {finished: Promise.resolve(), cancel() {}}}};
    const {reduced, ...layout} = opts;
    Object.assign(reader, layout);
    reader.start = 600;
    motion.reduce = reduced === true;
    try {
      await reader.next();
      assert.equal(reader.folds.length, 0);
      assert.equal(reader.start, opts.scrolled ? 1080 : 1200);
      assert.equal(reader.relocations, 1);
    } finally { motion.reduce = false; }
  }
});

test('swipe snapping folds only when advancing to another loaded page', async () => {
  for (const [origin, start, velocity, expectedPage, expectedFolds, expectedIndex] of [
    [1, 620, 0, 1, 0, 0],
    [1, 600, 2, 2, 1, 0],
    [3, 1800, 2, 1, 0, 1],
  ]) {
    const reader = new Renderer();
    reader.sections = [{}, {}];
    reader.animated = reader.pageCurl = true;
    reader.animationElement = {animate() {return {finished: Promise.resolve(), cancel() {}}}};
    reader.start = start;
    await reader.snap(velocity, 0, {startPage: origin});
    assert.equal(reader.folds.length, expectedFolds);
    assert.ok(reader.folds.every(fold => fold.removed));
    assert.equal(reader.page, expectedPage);
    assert.equal(reader.index, expectedIndex);
  }
});

const screenshot = 'data:image/jpeg;base64,/9j/';

test('drag updates the outgoing texture while the incoming page stays fixed until one commit', async () => {
  for (const spread of [false, true]) for (const rtl of [false, true]) {
    let captures = 0;
    capture = async () => {
      captures++;
      return screenshot;
    };
    try {
      const reader = new Renderer();
      reader.pageCurl = reader.animated = true;
      reader.rtl = rtl;
      reader.spread = spread;
      reader.start = 600;
      const drag = {curlOriginY:.75};
      reader.drag(drag, rtl ? 120 : -120);
      assert.equal(await drag.curl.ready, true);
      const [canvas] = reader.curls;
      assert.equal(canvas.spread, spread);
      const transform = `translate3d(${rtl ? 600 : -600}px,0,0)`;
      assert.equal(reader.activeTransform, transform);
      assert.deepEqual(Array.from(reader.crops[0]).slice(0,4), [60,110,1200,1600]);
      assert.deepEqual(canvas.frames[0], [.2,!rtl,.75]);
      assert.equal(reader.start,600);
      assert.equal(reader.relocations,0);

      reader.drag(drag, rtl ? 360 : -360);
      advanceFrames(16);
      assert.deepEqual(canvas.frames.at(-1), [.6,!rtl,.75]);
      assert.equal(reader.activeTransform, transform);
      assert.equal(reader.start,600);
      reader.endDrag(drag,1);
      const turn = reader.next();
      advanceFrames(500);
      await turn;
      assert.equal(captures,1);
      assert.deepEqual(canvas.frames.at(-1), [1,!rtl,.75]);
      assert.equal(reader.activeTransform,'');
      assert.equal(reader.start,1200);
      assert.equal(reader.relocations,1);
      assert.equal(reader.locked,false);
      assert.equal(canvas.removed,true);
      assert.equal(canvas.disposed,true);
    } finally { capture = undefined; }
  }
});

test('a short drag rebounds without a reading progress commit', async () => {
  capture = async () => screenshot;
  try {
    const reader = new Renderer();
    reader.pageCurl = reader.animated = true;
    const drag = {curlOriginY:.5};
    reader.drag(drag,-120);
    assert.equal(await drag.curl.ready,true);
    const [canvas] = reader.curls;
    reader.endDrag(drag,0);
    advanceFrames(200);
    await Promise.resolve();
    assert.equal(canvas.frames.at(-1)[0],0);
    assert.equal(reader.activeTransform,'');
    assert.equal(reader.start,600);
    assert.equal(reader.relocations,0);
    assert.equal(canvas.removed,true);
    assert.equal(canvas.disposed,true);
  } finally { capture = undefined; }
});

test('late native captures cannot revive a cancelled drag, and invalid captures still page normally', async () => {
  let resolveCapture;
  capture = () => new Promise(resolve => {resolveCapture = resolve});
  try {
    const reader = new Renderer();
    reader.animated = reader.pageCurl = true;
    const drag = {curlOriginY:.5};
    reader.drag(drag,-120);
    drag.cancelled = true;
    reader.endDrag(drag,0);
    resolveCapture(screenshot);
    assert.equal(await drag.curl.ready,false);
    assert.equal(reader.curls.length,0);
    assert.equal(reader.start,600);
    assert.equal(reader.relocations,0);

    capture = async () => 'unavailable';
    await reader.next();
    assert.equal(reader.curls.length,0);
    assert.equal(reader.start,1200);
    assert.equal(reader.relocations,1);
  } finally { capture = undefined; }
});

test('curl never captures with disabled/reduced motion, scrolling, vertical writing or document zoom', async () => {
  let captures = 0;
  capture = async () => {captures++; return null};
  for (const [flags, reduced, zoom] of [
    [{pageCurl:false}, false, 1],
    [{animated:false}, false, 1],
    [{}, true, 1],
    [{scrolled:true}, false, 1],
    [{vertical:true,rtl:true}, false, 1],
    [{}, false, 2],
  ]) {
    const reader = new Renderer();
    reader.animated = reader.pageCurl = true;
    Object.assign(reader, flags);
    reader.start = 600;
    motion.reduce = reduced;
    viewport.scale = zoom;
    try {
      await reader.next();
      assert.equal(captures,0);
      assert.equal(reader.start,flags.scrolled ? 1080 : 1200);
      assert.equal(reader.relocations,1);
    } finally { motion.reduce = false; viewport.scale = 1; }
  }
  capture = undefined;
});

test('inertial snapping cannot park in leading/trailing sentinel pages, including RTL', async () => {
  for (const rtl of [false, true]) {
    const r = new Renderer(); r.rtl = rtl;
    r.start = 4 * r.size; // Simulate native drag overshoot.
    await r.snap(2, 0); assert.equal(r.page, 3);
    assert.equal(r.signedOffset, (rtl ? -1 : 1) * 1800);
    r.start = 0; await r.snap(-2, 0); assert.equal(r.page, 1);
    assert.equal(r.visits.length, 0);
  }
});

test('normal chapter transitions remain available; trailing non-linear sections are not extra pages', async () => {
  const r = new Renderer(); r.sections = [{}, {}, {}, {linear: 'no'}]; r.index = 1;
  r.start = 1800; await r.next(); assert.equal(r.index, 2); assert.equal(r.page, 1);
  r.start = 1800; await r.next(); assert.equal(r.index, 2); assert.equal(r.page, 3);
  r.start = 600; await r.prev(); assert.equal(r.index, 1); assert.equal(r.page, 3);
  assert.deepEqual(Array.from(r.visits), [2, 1]);
});

test('scroll mode clamps to the last screen, short chapters and vertical writing included', async () => {
  for (const percent of [80, 90, 100]) for (const length of [300, 600, 1901]) for (const vertical of [false, true]) {
    const r = new Renderer(); r.scrolled = true; r.vertical = vertical; r.viewSize = length; r.start = 0;
    r.percent = String(percent);
    for (let i = 0; i < 10; i++) await r.next();
    assert.equal(r.start, Math.max(0, length - r.size));
    const count = r.relocations;
    await r.next(); assert.equal(r.relocations, count);
    await r.offset(length); assert.equal(r.start, Math.max(0, length - r.size));
    await r.offset(-100); assert.equal(r.start, 0);
    assert.equal(r.atStart, true);
    assert.equal(r.visits.length, 0);
  }
});

test('invalid section targets do not load the first chapter through null coercion', async () => {
  const r = new Renderer();
  for (const index of [null, undefined, NaN, -1, 1, .5, '0']) await r.go(index);
  assert.equal(r.visits.length, 0);
});

const progressSource = await readFile(new URL('../assets/foliate-js/src/progress.js', import.meta.url), 'utf8');
const { SectionProgress } = await import(`data:text/javascript;base64,${Buffer.from(progressSource).toString('base64')}`);
test('reported progress never exceeds 100 percent, including the reported 1.00010227620884', () => {
  for (const sections of [[{size: 100}], [{size: 50}, {size: 100}], [{size: 0}], []]) {
    const p = new SectionProgress(sections, 10, 10);
    for (const fraction of [-.01, 0, .5, 1, 1.00010227620884, Infinity, NaN]) {
      const result = p.getProgress(Math.max(0, sections.length - 1), fraction, .25);
      assert.ok(Number.isFinite(result.fraction));
      assert.ok(result.fraction >= 0 && result.fraction <= 1);
      assert.ok(result.time.total >= 0);
      assert.ok(result.location.next <= result.location.total);
    }
  }
});
