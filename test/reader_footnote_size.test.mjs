import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
const source = await readFile(new URL('../assets/foliate-js/src/footnote-size.js', import.meta.url), 'utf8');
const { footnoteBoxSize, attachFootnoteSizing, footnoteFontSize, footnoteBoxPosition, footnoteAnchorRect } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);

test('footnotes close from the transparent backdrop, including the page margins', async () => {
  const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const html = await readFile(new URL('../assets/foliate-js/index.html', import.meta.url), 'utf8');
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  const dom = new JSDOM(html);
  const { document } = dom.window;
  let closes = 0;
  const bind = book.slice(book.indexOf('const footnoteDialog ='), book.indexOf('const replaceFootnote ='));
  new Function('document', 'reader', 'callFlutter', bind)(document, { closeFootnote() {} }, name => {
    assert.equal(name, 'onFootnoteClose');
    closes++;
  });
  const backdrop = document.getElementById('footnote-backdrop');
  const dialog = document.getElementById('footnote-dialog');
  assert.equal(backdrop.hidden, true);
  dialog.style.display = 'block';
  backdrop.hidden = false;
  dialog.querySelector('main').click();
  assert.equal(closes, 0);
  backdrop.click();
  assert.equal(closes, 1);
  assert.equal(backdrop.hidden, true);
  assert.equal(dialog.style.display, 'none');
  dom.window.close();
});

test('footnote type follows the reader at 80 percent without changing its size', async () => {
  for (const size of [.6, 1, 1.4, 2, 3, 5]) {
    assert.ok(Math.abs(footnoteFontSize(size) - size * .8) < 1e-10);
    assert.ok(footnoteFontSize(size) < size);
  }
  for (const invalid of [undefined, null, '', 'invalid', 0, -1, Infinity, NaN]) {
    assert.ok(Math.abs(footnoteFontSize(invalid) - 1.12) < 1e-10);
  }
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  assert.match(book, /const footNoteStyle = \{\s*fontSize: footnoteFontSize\(style.fontSize\)/);
  assert.ok(book.includes('html { font-size: ${noteSizePx}px !important; }'));
  assert.match(book, /applyFootnoteTypography\(doc, sourceFontSize > 0/);
  assert.ok(!book.includes('style.fontSize = footnoteFontSize'));
});

test('short notes shrink; long notes grow beyond the former 400 x 200 limit', () => {
  const viewport = {width: 1400, height: 900};
  const short = footnoteBoxSize({...viewport, textLength: 8, contentHeight: 26});
  const long = footnoteBoxSize({...viewport, textLength: 900, contentHeight: 2400});
  assert.ok(short.width < long.width);
  assert.ok(short.height < long.height);
  assert.ok(long.width > 400 && long.height > 200);
});
test('outer box including padding and borders never exceeds 25 percent of viewport area', () => {
  for (const [width, height] of [[390,844], [844,390], [2810,950], [1366,768], [320,480], [80,120]]) {
    for (const desktop of [false, true]) for (const fontSize of [12,24,48]) for (const textLength of [0,10,200,50000]) {
      const box = footnoteBoxSize({width,height,fontSize,textLength,desktop,contentHeight:100000});
      assert.ok(box.width * box.height <= width * height * .25, JSON.stringify({width,height,box}));
      assert.ok(box.width <= width && box.height <= height);
      assert.ok(box.width > 0 && box.height > 0);
    }
  }
});
test('content height includes the border box and is capped only when needed', () => {
  const base = {width:1200,height:800,textLength:300,fontSize:20,chromeHeight:18};
  assert.equal(footnoteBoxSize({...base, contentHeight:80}).height, 98);
  const long = footnoteBoxSize({...base, contentHeight:2000});
  assert.equal(long.height, long.maxHeight);
});
test('desktop long notes show a taller reading area within the same area cap', () => {
  const base = {width:1400,height:900,textLength:2000,contentHeight:3000};
  const previous = footnoteBoxSize(base);
  const desktop = footnoteBoxSize({...base,desktop:true});
  assert.ok(desktop.height > previous.height * 1.25);
  assert.ok(desktop.width * desktop.height <= base.width * base.height / 4);
});
test('desktop medium notes expand but short notes still fit their content', () => {
  const base = {width:1400,height:900,fontSize:16,contentHeight:120};
  const medium = footnoteBoxSize({...base,textLength:120,desktop:true});
  assert.ok(medium.width >= 360 && medium.height >= 240);
  const short = { ...base,textLength:8,contentHeight:26 };
  const small = footnoteBoxSize({...short,desktop:true});
  assert.equal(small.width,footnoteBoxSize(short).width);
  assert.equal(small.height,footnoteBoxSize(short).height);
});
test('desktop chooses a fully fitting width instead of forcing a scrollable shape', () => {
  const box = footnoteBoxSize({width:1400,height:900,desktop:true,textLength:300,
    measureHeight: width => width < 700 ? 900 : 220});
  assert.ok(box.width >= 700);
  assert.equal(box.height, 240);
  assert.ok(box.width * box.height <= 1400 * 900 / 4);
});
test('very long measured notes stay within the cap instead of cropping the document', () => {
  const box = footnoteBoxSize({width:390,height:844,desktop:true,textLength:9000,
    measureHeight: () => 5000});
  assert.ok(box.width * box.height <= 390 * 844 / 4);
  assert.equal(box.height,box.maxHeight);
});
test('smaller resized viewport recomputes the cap instead of retaining previous dimensions', () => {
  const base = {textLength:5000,contentHeight:10000};
  const desktop = footnoteBoxSize({...base,width:1400,height:900});
  const phone = footnoteBoxSize({...base,width:390,height:844});
  assert.ok(phone.width < desktop.width);
  assert.ok(phone.width * phone.height <= 390 * 844 / 4);
});
test('vertical notes transpose the horizontal fitting policy along the writing axes', () => {
  for (const desktop of [false, true]) for (const textLength of [8, 120, 2000]) {
    const base = {width:900,height:900,desktop,textLength,fontSize:20};
    const horizontal = footnoteBoxSize({...base,contentHeight:360,chromeHeight:22});
    const vertical = footnoteBoxSize({...base,vertical:true,contentWidth:360,chromeWidth:22});
    assert.equal(vertical.width, horizontal.height);
    assert.equal(vertical.height, horizontal.width);
    assert.equal(vertical.maxWidth, horizontal.maxHeight);
  }
});
test('vertical fitting uses measured column width and preserves the area/screen limits', () => {
  for (const [width,height] of [[390,844],[844,390],[1400,900],[320,480],[80,120]]) {
    for (const desktop of [false,true]) {
      const measure = inline => inline < 700 ? 900 : 220;
      const vertical = footnoteBoxSize({width,height,desktop,vertical:true,textLength:300,
        contentWidth:4000,measureWidth:measure});
      const horizontal = footnoteBoxSize({width:height,height:width,desktop,textLength:300,
        contentHeight:4000,measureHeight:measure});
      assert.equal(vertical.width, horizontal.height);
      assert.equal(vertical.height, horizontal.width);
      assert.ok(vertical.width*vertical.height <= width*height*.25);
      assert.ok(vertical.width<=width && vertical.height<=height);
    }
  }
});
test('only notes lock scrolling to their writing block axis; book scrolling is unchanged', async () => {
  const paginator = await readFile(new URL('../assets/foliate-js/src/paginator.js', import.meta.url), 'utf8');
  const start = paginator.indexOf("    if (flow === 'scrolled')", paginator.indexOf('  #beforeRender('));
  const end = paginator.indexOf('} else if (this.mobileTouchPaging)', start);
  const branch = paginator.slice(start,end).replaceAll('this.#container','this.container')+'}';
  const renderScroll = new Function('vertical','flow',branch);
  for (const vertical of [true,false]) for (const footnote of [true,false]) {
    const renderer = {container:{style:{}},hasAttribute:()=>footnote};
    renderScroll.call(renderer,vertical,'scrolled');
    assert.equal(renderer.container.style.overflowX,footnote&&!vertical?'hidden':'auto');
    assert.equal(renderer.container.style.overflowY,footnote&&vertical?'hidden':'auto');
  }
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  assert.match(book,/renderer\.setAttribute\('footnote', ''\)/);
});
test('vertical sizer measures the horizontal flow and preserves end padding for both directions', () => {
  const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  for (const mode of ['vertical-rl','vertical-lr']) {
    const dom = new JSDOM('<div id="note" style="box-sizing:border-box;padding:8px;border:1px solid"></div>');
    const content = new JSDOM(`<body style="writing-mode:${mode};font-size:24px;margin:0;padding-left:24px"><p>竖排注释</p></body>`);
    const win = dom.window;
    win.ResizeObserver = class {observe() {} disconnect() {}};
    win.requestAnimationFrame = () => 1;
    win.cancelAnimationFrame = () => {};
    content.window.document.createRange = () => ({selectNodeContents() {},
      getBoundingClientRect: () => ({width:36,height:99999})});
    const dialog = win.document.querySelector('#note');
    const sizing = attachFootnoteSizing(dialog,content.window.document);
    assert.equal(dialog.style.width,'78px', '36px text + 24px end space + 18px outer chrome');
    assert.ok(parseFloat(dialog.style.height)>78, 'vertical note is taller than it is wide');
    sizing.destroy(); win.close(); content.window.close();
  }
});
test('sizer measures text rather than the previous oversized iframe body', () => {
  const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const dom = new JSDOM('<div id="note" style="box-sizing:border-box;padding:8px;border:1px solid"></div>');
  const content = new JSDOM('<body style="font-size:24px;margin:0"><p>短注释</p></body>');
  const win = dom.window;
  win.ResizeObserver = class {observe() {} disconnect() {}};
  win.requestAnimationFrame = () => 1;
  win.cancelAnimationFrame = () => {};
  content.window.document.createRange = () => ({selectNodeContents() {}, getBoundingClientRect: () => ({height:36})});
  Object.defineProperty(content.window.document.body, 'scrollHeight', {value:99999});
  const dialog = win.document.querySelector('#note');
  const sizing = attachFootnoteSizing(dialog, content.window.document);
  assert.equal(dialog.style.height, '54px');
  const width = dialog.style.width;
  sizing.destroy();
  win.dispatchEvent(new win.Event('resize'));
  assert.equal(dialog.style.width, width);
  win.close(); content.window.close();
});
test('opening hides the provisional box until the reader has laid out the note', async () => {
  const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  const dom = new JSDOM('<div id="note"><iframe style="visibility:hidden"></iframe></div>');
  const win = dom.window, dialog = win.document.querySelector('#note');
  const iframe = dialog.firstElementChild, doc = iframe.contentDocument;
  doc.body.textContent = '短注释';
  let height = 900, next;
  doc.createRange = () => ({selectNodeContents() {}, getBoundingClientRect: () => ({height})});
  win.ResizeObserver = class {observe() {} disconnect() {}};
  win.requestAnimationFrame = callback => { next = callback; return 1; };
  win.cancelAnimationFrame = () => { next = null; };
  const sizing = attachFootnoteSizing(dialog, doc);
  assert.equal(dialog.style.visibility, 'hidden');
  const provisional = parseFloat(dialog.style.height);
  next();
  assert.equal(dialog.style.visibility, 'hidden', 'font loading still in progress');
  height = 36;
  next = null;
  iframe.style.visibility = '';
  await Promise.resolve();
  next();
  assert.equal(dialog.style.visibility, '');
  assert.ok(parseFloat(dialog.style.height) < provisional);
  sizing.destroy();
  win.close();
});

test('HTML div popup no longer calls dialog-only APIs and reconnects sizing on each note', async () => {
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  assert.ok(!book.includes('footnoteDialog.showModal()'));
  assert.ok(!book.includes('footnoteDialog.close()'));
  assert.match(book, /attachFootnoteSizing\(footnoteDialog, doc, \{\s*desktop: style.desktopPageInput === true/);
  assert.match(book, /footnoteSizing\?\.destroy\(\)/);
  assert.match(book, /renderer.setStyles\(css \+ footnoteLayoutCSS\)/);
  assert.match(source, /padding-block-end: 1em !important/);
  assert.match(source, /display: flow-root !important/);
  const html = await readFile(new URL('../assets/foliate-js/index.html', import.meta.url), 'utf8');
  assert.ok(!html.includes('max-height: 200px'));
  assert.match(html, /box-sizing: border-box/);
});

test('mobile sizing includes end padding in portrait and landscape without exceeding the area cap', () => {
  const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT}/package.json`)('jsdom');
  for (const [width,height] of [[390,844],[844,390]]) {
    for (const contentHeight of [36,4000]) {
      const dom = new JSDOM('<div id="note" style="box-sizing:border-box;padding:8px;border:1px solid"></div>');
      const content = new JSDOM('<body style="font-size:24px;margin:0;padding-bottom:24px"><p>移动端末行</p></body>');
      const win = dom.window;
      Object.defineProperty(win,'innerWidth',{value:width});
      Object.defineProperty(win,'innerHeight',{value:height});
      win.ResizeObserver = class {observe() {} disconnect() {}};
      win.requestAnimationFrame = () => 1;
      win.cancelAnimationFrame = () => {};
      content.window.document.createRange = () => ({selectNodeContents() {},
        getBoundingClientRect: () => ({height:contentHeight})});
      const dialog = win.document.querySelector('#note');
      const sizing = attachFootnoteSizing(dialog,content.window.document,{desktop:false});
      const boxWidth=parseFloat(dialog.style.width),boxHeight=parseFloat(dialog.style.height);
      assert.ok(boxWidth*boxHeight<=width*height*.25);
      if (contentHeight===36) assert.equal(boxHeight,36+24+18);
      sizing.destroy();win.close();content.window.close();
    }
  }
});


test('annotation uses the nearest available corner in all four quadrants', () => {
  for (const [x,y,left,top] of [[100,100,126,126],[900,100,594,126],[100,700,126,494],[900,700,594,494]]) {
    const position = footnoteBoxPosition({width:1000,height:800,boxWidth:300,boxHeight:200,
      anchor:{left:x,top:y,right:x+20,bottom:y+20}});
    assert.deepEqual(position,{left,top});
  }
});
test('annotation stays inside resized/zoomed viewports, with offscreen anchors centered', () => {
  for (const [width,height] of [[390,844],[844,390],[320,480]]) {
    const size=footnoteBoxSize({width,height,textLength:2000});
    for (const x of [0,width/2,width-1]) for (const y of [0,height/2,height-1]) {
      const pos=footnoteBoxPosition({width,height,left:30,top:20,boxWidth:size.width,boxHeight:size.height,
        anchor:{left:x+30,right:x+31,top:y+20,bottom:y+21}});
      assert.ok(pos.left>=30 && pos.top>=20);
      assert.ok(pos.left+size.width<=width+30 && pos.top+size.height<=height+20);
    }
  }
  assert.deepEqual(footnoteBoxPosition({width:800,height:600,boxWidth:200,boxHeight:100,
    anchor:{left:-100,right:-90,top:10,bottom:20}}),{left:300,top:250});
});
test('annotation anchor coordinates account for nested scaled chapter frames', () => {
  const root={};
  const parent={frameElement:{offsetWidth:500,offsetHeight:400,clientLeft:0,clientTop:0,
    getBoundingClientRect:()=>({left:20,top:30,width:1000,height:800}),ownerDocument:{defaultView:root}}};
  const element={isConnected:true,ownerDocument:{defaultView:parent},
    getBoundingClientRect:()=>({left:10,top:15,right:20,bottom:25})};
  assert.deepEqual(footnoteAnchorRect(element,root),{left:40,top:60,right:60,bottom:80});
  element.isConnected=false;
  assert.equal(footnoteAnchorRect(element,root),null);
});
