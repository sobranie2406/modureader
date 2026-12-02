import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
const source = await readFile(new URL('../assets/foliate-js/src/touch-paging.js', import.meta.url), 'utf8');
const { touchPageDirection: direction } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const gesture = (dx, dy = 0, extra = {}) => direction({ dx, dy, duration: 300, size: 390, ...extra });

test('small tap jitter does not turn even when fast', () => {
  for (const dx of [-11, -5, 0, 5, 11]) assert.equal(gesture(dx, 0, { duration: 1 }), 0);
  assert.equal(gesture(20), 0);
});
test('short flick or long slow swipe turns exactly one page', () => {
  assert.equal(gesture(-20, 0, { duration: 40 }), 1);
  assert.equal(gesture(20, 0, { duration: 40 }), -1);
  assert.equal(gesture(-80, 8, { duration: 1000 }), 1);
  assert.equal(gesture(900), -1);
});
test('vertical and ambiguous diagonal motion does not page horizontal books', () => {
  for (const [x, y] of [[3, 100], [-40, 40], [40, 40], [-70, 80]])
    assert.equal(gesture(x, y), 0);
});
test('RTL and vertical-writing use their own page axis', () => {
  assert.equal(gesture(-80, 0, { rtl: true }), -1);
  assert.equal(gesture(80, 0, { rtl: true }), 1);
  assert.equal(gesture(0, -80, { vertical: true, rtl: true }), 1);
  assert.equal(gesture(80, 0, { vertical: true }), 0);
});
test('cancelled pinch/selection gestures and invalid layout never page', () => {
  assert.equal(gesture(-100, 0, { cancelled: true }), 0);
  assert.equal(gesture(-100, 0, { size: 0 }), 0);
  assert.equal(gesture(NaN), 0);
});
test('mobile-only pagination locks both scroll axes; quick mark keeps capture priority', async () => {
  const paginator = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
  assert.match(paginator, /else if \(this.mobileTouchPaging\) \{[\s\S]*?overflowX = 'hidden'[\s\S]*?overflowY = 'hidden'/);
  assert.match(paginator, /touchcancel/);
  assert.match(paginator, /doc.addEventListener\('pointerdown', rememberSelection, true\)/);
  assert.match(paginator, /this.#selectionAtPointerDown \|\|/);
  assert.match(paginator, /touchPageDirection\(\{ dx, dy/);
  const quick = await readFile(new URL('../assets/foliate-js/src/quick-mark.js', import.meta.url), 'utf8');
  assert.match(quick, /capture: true, passive: false/);
  assert.match(quick, /stopImmediatePropagation/);
});

async function touchReaderFixture() {
  const paginator = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
  const handlers = paginator.slice(paginator.indexOf('  #onTouchStart(e) {'), paginator.indexOf('  // allows one to process rects'));
  return runInNewContext(`class Reader {
    #touchState; #touchScrolled; #selectionAtPointerDown = false;
    #suppressTouchClickUntil = 0; #locked = false; #isSnapping = false;
    #pendingRelocate; #rtl = false;
    #container = {scrollLeft:390,scrollTop:0,getBoundingClientRect:()=>({top:20,height:400})};
    mobileTouchPaging = true; tapOnlyPageTurn = true; scrolled = false;
    scrollProp = 'scrollLeft'; page = 1; size = 390; events = []; turns = 0;
    curlEnabled = false; drags = []; directions = []; cleanupCount = 0;
    set rtl(value) {this.#rtl = value}
    dispatchEvent(e) {this.events.push(e.type)}
    snap() {this.turns++;return Promise.resolve()}
    #turnPage() {this.turns++;return Promise.resolve()}
    #canPageCurl() {return this.curlEnabled}
    #updatePageCurlDrag(state, dx) {
      if (!this.curlEnabled) return;
      this.drags.push({dx, originY:state.curlOriginY});
      state.curl = {};
    }
    #endPageCurlDrag(state, direction) {
      this.directions.push(direction);
      if (!direction && state.curl) this.#clearPageCurl(state.curl);
    }
    #clearPageCurl() {this.cleanupCount++}
    get offset() {return this.#container.scrollLeft}
    get suppressed() {return this.#suppressTouchClickUntil > Date.now()}
    start(e) {this.#onTouchStart(e)} move(e) {this.#onTouchMove(e)}
    end(e) {this.#onTouchEnd(e)} cancel(e) {this.#onTouchCancel(e)}
    ${handlers}
  }; Reader`, {window:{getSelection:()=>''},globalThis:{visualViewport:{scale:1}},
    CustomEvent:class {constructor(type){this.type=type}},
    requestAnimationFrame:fn=>fn(),Date,Promise,touchPageDirection:direction});
}

function touchEvent(x, y, {end = false, timeStamp = 100} = {}) {
  const point = {screenX:x, screenY:y, clientY:y};
  return {changedTouches:[point], touches:end?[]:[point], timeStamp, cancelable:true,
    prevented:false, preventDefault(){this.prevented=true}};
}

test('tap-only actual handlers block swipes and pull gestures but preserve taps', async () => {
  const Reader = await touchReaderFixture();
  for(const [dx,dy,drag] of [[-100,0,true],[100,0,true],[0,100,true],[-50,-80,true],[0,0,false],[3,2,false]]) {
    const reader=new Reader();
    reader.curlEnabled=true;
    reader.start(touchEvent(200,300));reader.move(touchEvent(200+dx,300+dy));
    const end=touchEvent(200+dx,300+dy,{end:true});reader.end(end);
    assert.equal(reader.offset,390);assert.equal(reader.turns,0);
    assert.equal(reader.events.length,0);
    assert.equal(reader.drags.length,0);
    assert.equal(end.prevented,drag);assert.equal(reader.suppressed,drag);
  }
});

test('only a horizontal touch updates the curl and a cancelled gesture never turns the page', async () => {
  const Reader = await touchReaderFixture();
  for (const [dx, dy, rtl, cancelled, axis, expectedDrag, expectedDirection] of [
    [-110, 0, false, false, 'scrollLeft', true, 1],
    [110, 0, true, false, 'scrollLeft', true, 1],
    [-110, 0, false, true, 'scrollLeft', true, 0],
    [0, 110, false, false, 'scrollLeft', false, 0],
    [0, -110, false, false, 'scrollTop', false, 1],
  ]) {
    const reader = new Reader();
    reader.tapOnlyPageTurn = false;
    reader.curlEnabled = true;
    reader.scrollProp = axis;
    reader.rtl = rtl;
    reader.start(touchEvent(200,120));
    reader.move(touchEvent(200+dx,120+dy,{timeStamp:160}));
    assert.equal(reader.turns,0);
    assert.equal(reader.offset,390);
    assert.equal(reader.drags.length,expectedDrag ? 1 : 0);
    if (expectedDrag) {
      assert.equal(reader.drags[0].dx,dx);
      assert.equal(reader.drags[0].originY,.25);
    }
    const end = touchEvent(200+dx,120+dy,{end:true,timeStamp:200});
    if (cancelled) reader.cancel(end); else reader.end(end);
    assert.equal(reader.directions[0],expectedDirection);
    assert.equal(reader.turns,Math.abs(expectedDirection));
    assert.equal(reader.cleanupCount,cancelled ? 1 : 0);
  }
});
