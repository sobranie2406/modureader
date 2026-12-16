import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const source = await readFile(new URL('../assets/foliate-js/src/desktop-page-input.js', import.meta.url), 'utf8');
const { desktopPageKey, desktopDragDirection, installDesktopPageInput, readerShortcutAction } = await import(
  `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const settle = () => new Promise(resolve => setImmediate(resolve));
test('WebView arrows use tap sides only on vertical paginated text, including after live settings changes', async () => {
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  const method = book.slice(book.indexOf('  installDesktopInput(doc) {'), book.indexOf('  turnFromKeyboard(direction) {'));
  const bridge = book.slice(book.indexOf('window.setDocumentReaderActive ='), book.indexOf('window.setPdfReadingView ='));
  const normal = {'0:arrowleft':'previous','0:arrowright':'next'};
  const swapped = {'0:arrowleft':'next','0:arrowright':'previous'};
  for (const [vertical, scrolled, pdf, followsSides] of [
    [true,false,false,true], [false,false,false,false], [true,true,false,false], [true,false,true,false],
  ]) {
    const doc = new EventTarget(), installed = new WeakMap(), turns = [];
    doc.getSelection = () => '';
    const renderer = {vertical, scrolled, getContents:()=>[{doc}]};
    const reader = {view:{renderer, next:()=>turns.push(1), prev:()=>turns.push(-1)}};
    const window = {isFootNoteOpen:()=>false};
    const style = {desktopPageInput:true, readerShortcuts:normal, verticalReaderShortcuts:swapped};
    new Function('installDesktopPageInput','desktopInputDocuments','style','window','isPdf',
      'return ({' + method + '}).installDesktopInput')(installDesktopPageInput,installed,style,window,pdf).call(reader,doc);
    new Function('window','reader','autoScroll',bridge)(window,reader,{});
    const press = async key => {
      const event = new Event('keydown',{cancelable:true});
      doc.dispatchEvent(Object.assign(event,{key}));
      assert.ok(event.defaultPrevented);
      await settle();
    };
    await press('ArrowLeft'); await press('ArrowRight');
    window.setDocumentReaderActive(true,true,normal);
    await press('ArrowLeft');
    assert.deepEqual(turns, followsSides ? [1,-1,-1] : [-1,1,-1]);
    installed.get(doc).destroy();
  }
});

test('comparison disables source keys without disabling source gestures', async () => {
  const book = await readFile(new URL('../assets/foliate-js/src/book.js', import.meta.url), 'utf8');
  const bridge = book.slice(book.indexOf('window.setDocumentReaderActive ='), book.indexOf('window.setPdfReadingView ='));
  const reader = { view: { renderer: {} } }, window = {};
  const stopped=[];
  new Function('window', 'reader', 'autoScroll', bridge)(window, reader,{stop:reason=>stopped.push(reason)});
  const doc = new EventTarget(); doc.getSelection = () => '';
  const turns = [], pans = [];
  const input = installDesktopPageInput(doc, {
    enabled: () => reader.keyboardActive,
    nativeKeysEnabled: () => reader.keyboardActive,
    turnPage: direction => turns.push(direction),
    panArrow: key => { pans.push(key); return true; },
  });
  const arrow = () => {
    const event = new Event('keydown', { cancelable: true });
    Object.assign(event, { key: 'ArrowRight' }); doc.dispatchEvent(event);
    return event.defaultPrevented;
  };
  window.setDocumentReaderActive(true, false);
  assert.equal(reader.keyboardActive, false);
  assert.equal(reader.view.renderer.readerActive, true);
  assert.equal(arrow(), false);
  assert.equal(input.panFromKeyboard('arrowright'), false);
  await settle(); assert.deepEqual(turns, []); assert.deepEqual(pans, []);
  window.setDocumentReaderActive(true, true);
  assert.equal(reader.keyboardActive, true);
  assert.equal(arrow(), true);
  assert.deepEqual(pans, ['arrowright']);
  window.setDocumentReaderActive(false, true);
  assert.equal(reader.keyboardActive, false);
  assert.equal(reader.view.renderer.readerActive, false);
  assert.deepEqual(stopped,['inactive']);
  window.setDocumentReaderActive(true);
  assert.equal(reader.keyboardActive, true);
  input.destroy();
});
test('zoom arrows pan before shortcut mapping, including native fallback, without stealing editor keys', async () => {
  const doc=new EventTarget();doc.getSelection=()=>'';
  const pans=[],turns=[],actions=[];
  const input=installDesktopPageInput(doc,{enabled:()=>true,turnPage:d=>turns.push(d),
    shortcuts:()=>({'0:arrowup':'playPause','0:arrowright':'next'}),onAction:a=>actions.push(a),
    panArrow:key=>{if(!['arrowleft','arrowright','arrowup','arrowdown'].includes(key))return false;pans.push(key);return true;}});
  const send=(key,extra={})=>{const e=new Event('keydown',{cancelable:true});Object.assign(e,{key,...extra});doc.dispatchEvent(e);return e.defaultPrevented;};
  for(const key of ['ArrowLeft','ArrowRight','ArrowUp','ArrowDown']) assert.equal(send(key),true);
  assert.equal(send('ArrowRight',{ctrlKey:true}),false);
  assert.equal(send('ArrowRight',{isComposing:true}),false);
  assert.equal(input.panFromKeyboard('arrowleft'),true);
  doc.activeElement={isContentEditable:true};assert.equal(input.panFromKeyboard('arrowright'),false);
  doc.getSelection=()=> 'selected';assert.equal(send('ArrowDown'),false);
  await settle();assert.deepEqual(turns,[]);assert.deepEqual(actions,[]);assert.equal(pans.length,5);
  input.destroy();
});
test('selection marks require a live selection and ignore repeats, composition and editors', () => {
  const doc = new EventTarget(), actions = [];
  doc.getSelection = () => '';
  const controller = installDesktopPageInput(doc, {enabled:()=>true,
    shortcuts:()=>({'0:1':'highlight','0:2':'underline','1:j':'squiggly'}),onAction:a=>actions.push(a)});
  const send=(key,props={})=>{
    const event = Object.assign(new Event('keydown',{cancelable:true}),{key,...props});
    doc.dispatchEvent(event);
    return event.defaultPrevented;
  };
  assert.equal(send('1'),false);
  assert.equal(controller.actionFromKeyboard('underline'),false);
  doc.getSelection=()=> 'selected';
  assert.equal(send('1'),true);
  send('1',{repeat:true});
  send('2',{isComposing:true});
  send('j',{ctrlKey:true});
  assert.equal(controller.actionFromKeyboard('underline'),true);
  doc.activeElement={isContentEditable:true};
  assert.equal(controller.actionFromKeyboard('highlight'),false);
  assert.deepEqual(actions,['highlight','squiggly','underline']);
  controller.destroy();
});

test('shifted symbols use the same binding as native key capture', () => {
  assert.equal(readerShortcutAction({key:'!',code:'Digit1',shiftKey:true}, {'2:1':'menu'}),'menu');
  assert.equal(readerShortcutAction({key:'{',code:'BracketLeft',shiftKey:true}, {'2:[':'previous'}),'previous');
});
test('custom bindings replace defaults and match modifiers without stealing editors', async () => {
  const bindings = {'0:n':'next', '1:m':'menu', '0:p':'playPause', '0:[':'previousPassage'};
  assert.equal(readerShortcutAction({key:'m',ctrlKey:true},bindings),'menu');
  assert.equal(readerShortcutAction({key:'m'},bindings),null);
  assert.equal(readerShortcutAction({key:'m',ctrlKey:true,shiftKey:true},bindings),null);
  assert.equal(readerShortcutAction({key:'p',isComposing:true},bindings),null);
  assert.equal(readerShortcutAction({key:'p',target:{isContentEditable:true}},bindings),null);
  const doc = new EventTarget(); doc.getSelection = () => '';
  const actions = [], turns = [];
  const controller = installDesktopPageInput(doc, {enabled:()=>true,
    shortcuts:()=>bindings, onAction:a=>actions.push(a), turnPage:d=>turns.push(d)});
  const send = (key, repeat=false) => {const e = new Event('keydown',{cancelable:true});
    Object.assign(e,{key,repeat}); doc.dispatchEvent(e); return e.defaultPrevented;};
  assert.equal(send('ArrowRight'),false);
  assert.equal(send('n'),true); await settle(); assert.deepEqual(turns,[1]);
  assert.equal(send('p'),true); assert.equal(send('p',true),true);
  assert.deepEqual(actions,['playPause']);
  doc.getSelection = () => 'selected'; assert.equal(send('p'),false);
  assert.equal(controller.actionFromKeyboard('playPause'),true);
  assert.equal(controller.actionFromKeyboard('menu'),false);
  doc.activeElement = {isContentEditable:true};
  assert.equal(controller.actionFromKeyboard('playPause'),false);
  doc.activeElement = null;
  doc.getSelection = () => ''; assert.equal(controller.actionFromKeyboard('playPause'),true);
  assert.deepEqual(actions,['playPause','playPause','playPause']);
  controller.destroy(); assert.equal(send('p'),false);
});
test('reader toggle pauses playing audio and resumes paused audio behind active-state guards', async () => {
  const source = await readFile(new URL('../lib/page/reading_page.dart', import.meta.url), 'utf8');
  const start = source.indexOf('Future<void> handleReaderShortcut(');
  const method = source.slice(start, source.indexOf('\n  @override', start));
  assert.match(method, /_canUseNarrationKeys/);
  assert.match(method, /_canUsePageKeys/);
  assert.match(method, /_shortcutBusy/);
  assert.match(method, /state != TtsStateEnum.playing && state != TtsStateEnum.paused/);
  assert.match(method, /case 'playPause':\s*if \(state == TtsStateEnum.playing\) \{\s*await audioHandler.pause\(\);\s*\} else \{\s*await audioHandler.play\(\);/);
  assert.doesNotMatch(method, /case '(play|pause)':/);
});
function fixture() {
  const doc = new EventTarget();
  doc.defaultView = new EventTarget();
  let selection = '', enabled = true;
  doc.getSelection = () => selection;
  const turns = [];
  const controller = installDesktopPageInput(doc, { enabled: () => enabled,
    turnPage: async d => { turns.push(d); } });
  const send = (type, props = {}) => {
    const e = new Event(type, { cancelable: true });
    Object.assign(e, props);
    doc.dispatchEvent(e);
    return e;
  };
  const point = (type, x, y = 10, extra = {}) => send(type,
    { pointerType: 'mouse', pointerId: 1, button: 0, clientX: x, clientY: y, ...extra });
  return { doc, turns, send, point, controller,
    select(value) { selection = value; send('selectionchange'); },
    disable() { enabled = false; } };
}
test('all directions mean discrete previous/next, not native movement', () => {
  for (const key of ['ArrowRight', 'ArrowDown', 'PageDown', ' '])
    assert.equal(desktopPageKey({ key }), 1);
  for (const key of ['ArrowLeft', 'ArrowUp', 'PageUp'])
    assert.equal(desktopPageKey({ key }), -1);
  for (const flag of ['shiftKey', 'ctrlKey', 'metaKey', 'altKey', 'isComposing', 'defaultPrevented'])
    assert.equal(desktopPageKey({ key: 'ArrowRight', [flag]: true }), 0);
  assert.equal(desktopPageKey({ key: 'ArrowRight', composedPath: () => [{isContentEditable:true}] }), 0);
  assert.equal(desktopPageKey({ key: 'ArrowLeft', composedPath: () => [{matches:()=>true}] }), 0);
});
test('Ctrl brackets work only when enabled and leave editing/modifiers untouched', () => {
  for (const [key,code,d] of [['[','BracketLeft',-1],[']','BracketRight',1]]) {
    assert.equal(desktopPageKey({key,code,ctrlKey:true}),0);
    assert.equal(desktopPageKey({key,code,ctrlKey:true},true),d);
    assert.equal(desktopPageKey({key:'Unidentified',code,ctrlKey:true},true),d);
    for(const flag of ['shiftKey','altKey','metaKey','isComposing'])
      assert.equal(desktopPageKey({key,ctrlKey:true,[flag]:true},true),0);
    assert.equal(desktopPageKey({key,ctrlKey:true,target:{isContentEditable:true}},true),0);
  }
});
test('native-key fallback shares selection and editor guards without taking focus',async()=>{
  const f=fixture();
  assert.equal(f.controller.turnFromKeyboard(1),true);await settle();
  assert.deepEqual(f.turns,[1]);
  f.doc.activeElement={isContentEditable:true};
  assert.equal(f.controller.turnFromKeyboard(-1),false);
  f.doc.activeElement=null;f.select('text');
  assert.equal(f.controller.turnFromKeyboard(-1),false);
  f.select('');f.disable();assert.equal(f.controller.turnFromKeyboard(-1),false);
  assert.deepEqual(f.turns,[1]);
});
test('Ctrl-bracket setting updates a live DOM handler without reopening',async()=>{
  const doc=new EventTarget();doc.getSelection=()=>null;
  let enabled=false;const turns=[];
  const controller=installDesktopPageInput(doc,{enabled:()=>true,ctrlBrackets:()=>enabled,turnPage:d=>turns.push(d)});
  const send=()=>{const e=new Event('keydown',{cancelable:true});Object.assign(e,{key:']',ctrlKey:true});doc.dispatchEvent(e);return e.defaultPrevented};
  assert.equal(send(),false);enabled=true;assert.equal(send(),true);await settle();
  assert.deepEqual(turns,[1]);enabled=false;assert.equal(send(),false);controller.destroy();
});
test('empty-space drag turns one page, jitter and ambiguous diagonals do not', () => {
  for (const [x,y,wanted] of [[-60,0,1],[60,0,-1],[0,-60,1],[0,60,-1],[20,0,0],[-60,60,0]])
    assert.equal(desktopDragDirection(x,y), wanted);
});
test('actual DOM handlers consume arrow keys including repeat while navigating', async () => {
  const f = fixture();
  assert.equal(f.send('keydown', {key:'ArrowRight'}).defaultPrevented, true);
  assert.equal(f.send('keydown', {key:'ArrowRight', repeat:true}).defaultPrevented, true);
  await settle();
  assert.deepEqual(f.turns,[1]);
  f.send('keydown', {key:'ArrowUp'}); await settle();
  assert.deepEqual(f.turns,[1,-1]);
  f.disable();
  assert.equal(f.send('keydown',{key:'ArrowDown'}).defaultPrevented,false);
});
test('drag consumes synthetic click, but never disables native text selection', async () => {
  const f = fixture();
  assert.equal(f.point('pointerdown',200).defaultPrevented,false);
  assert.equal(f.point('pointermove',70).defaultPrevented,false);
  assert.equal(f.point('pointerup',70).defaultPrevented,true);
  assert.equal(f.send('click').defaultPrevented,true);
  await settle(); assert.deepEqual(f.turns,[1]);
});
test('existing/new selection, touch, right click, blur and cancellation never page', async () => {
  for (const mode of ['existing','new','touch','right','blur','cancel','leave']) {
    const f = fixture();
    if (mode === 'existing') f.select('already selected');
    f.point('pointerdown',200,10,mode==='touch'?{pointerType:'touch'}:mode==='right'?{button:2}:{});
    if (mode === 'new') { f.select('new selected text'); f.select(''); }
    if (mode === 'blur') f.doc.defaultView.dispatchEvent(new Event('blur'));
    if (mode === 'cancel') f.send('pointercancel');
    if (mode === 'leave') f.send('mouseleave');
    f.point('pointerup',70); await settle();
    assert.deepEqual(f.turns,[],mode);
  }
});
test('destroy detaches handlers and releases pending gesture', async () => {
  const f = fixture(); f.point('pointerdown',200); f.controller.destroy();
  assert.equal(f.send('keydown',{key:'ArrowDown'}).defaultPrevented,false);
  f.point('pointerup',70); await settle(); assert.deepEqual(f.turns,[]);
});
test('runtime wires mobile keyboard and desktop-only mouse input for every chapter', async () => {
  const book=await readFile(new URL('../assets/foliate-js/src/book.js',import.meta.url),'utf8');
  const dart=await readFile(new URL('../lib/page/book_player/epub_player.dart',import.meta.url),'utf8');
  assert.match(book,/this\.installDesktopInput\(document\)/);
  assert.match(book,/this\.installDesktopInput\(doc\)/);
  assert.match(book,/style\.desktopPageInput === true && this\.keyboardActive !== false && !window\.isFootNoteOpen\(\)/);
  assert.match(book,/nativeKeysEnabled: \(\) => this\.keyboardActive !== false && !window\.isFootNoteOpen\(\)/);
  assert.match(book,/focusOnPointerDown: enabled/);
  assert.match(dart,/desktopPageInput: \$\{AnxPlatform\.isDesktop\}/);
  const initial=await readFile(new URL('../lib/utils/webView/gererate_url.dart',import.meta.url),'utf8');
  assert.match(initial,/'desktopPageInput': AnxPlatform\.isDesktop/);
  const legacy=await readFile(new URL('../lib/utils/webView/webview_initial_variable.dart',import.meta.url),'utf8');
  assert.match(legacy,/desktopPageInput: \$\{AnxPlatform\.isDesktop\}/);
  assert.match(initial,/'keyboardShortcutTurnPage': stylePrefs\.keyboardShortcutTurnPage/);
  assert.match(dart,/keyboardShortcutTurnPage: \$\{stylePrefs\.keyboardShortcutTurnPage\}/);
  assert.match(legacy,/keyboardShortcutTurnPage: \$\{Prefs\(\)\.keyboardShortcutTurnPage\}/);
  assert.match(book,/ctrlBrackets: \(\) => style\.keyboardShortcutTurnPage === true/);
  const page=await readFile(new URL('../lib/page/reading_page.dart',import.meta.url),'utf8');
  assert.match(page,/readerOwnsPageKeys\(_readerFocusNode, _readerWebViewFocusScope/);
  assert.match(page,/turnPageFromKeyboard\(direction\)/);
});

test('mobile native remote keys page without enabling DOM keys or mouse drags', async () => {
  const doc = new EventTarget();
  doc.getSelection = () => '';
  let allowed = true;
  const turns = [];
  const controller = installDesktopPageInput(doc, {
    enabled: () => false, nativeKeysEnabled: () => allowed,
    turnPage: direction => turns.push(direction),
  });
  const key = new Event('keydown', { cancelable: true });
  Object.assign(key, { key: 'ArrowDown' });
  doc.dispatchEvent(key);
  assert.equal(key.defaultPrevented, false);
  await settle(); assert.deepEqual(turns, []);
  assert.equal(controller.turnFromKeyboard(1), true);
  await settle(); assert.deepEqual(turns, [1]);
  doc.activeElement = { isContentEditable: true };
  assert.equal(controller.turnFromKeyboard(-1), false);
  doc.activeElement = null; allowed = false;
  assert.equal(controller.turnFromKeyboard(-1), false);
  controller.destroy();
});

test('completed reader taps restore the book WebView on desktops even with AI open', async () => {
  const dart=await readFile(new URL('../lib/page/book_player/epub_player.dart',import.meta.url),'utf8');
  const page=await readFile(new URL('../lib/page/reading_page.dart',import.meta.url),'utf8');
  const click=dart.slice(dart.indexOf('  void onClick('), dart.indexOf('  void onClick(')+2200);
  assert.match(click,/readingPageKey\.currentState\?\.focusReaderFromTap\(\)/);
  const start=page.indexOf('  void focusReaderFromTap()');
  const method=page.slice(start,page.indexOf('\n  }',start));
  assert.match(method,/!AnxPlatform\.isDesktop/);
  assert.match(method,/_focusReaderSurface\(\)/);
  assert.doesNotMatch(method,/_aiChat/);
  const focusStart=page.indexOf('  void _focusReaderSurface()');
  const focus=page.slice(focusStart,page.indexOf('\n  }',focusStart));
  assert.match(focus,/AnxPlatform\.isWindows \|\| AnxPlatform\.isLinux/);
  assert.match(focus,/_readerWebViewFocusScope.requestFocus\(\)/);
  assert.match(focus,/restoreNativeReaderFocus/);
  assert.match(focus,/requestNativeFocus/);
  assert.doesNotMatch(focus,/_readerFocusNode\.requestFocus/);
  assert.match(dart,/return webViewController\.requestFocus\(\)/);
  const native=await readFile(new URL('../macos/Runner/MainFlutterWindow.swift',import.meta.url),'utf8');
  assert.doesNotMatch(native,/makeFirstResponder\(controller\.view\)/);
});

test('desktop mouse selection regains document focus without affecting touch or clearing ranges', () => {
  const doc = new EventTarget();
  doc.defaultView = new EventTarget();
  let focused = false, focusCalls = 0, enabled = true, mac = true;
  doc.hasFocus = () => focused;
  doc.defaultView.focus = () => { focused = true; focusCalls++; };
  doc.getSelection = () => 'existing selection';
  const controller = installDesktopPageInput(doc, { enabled: () => enabled,
    focusOnPointerDown: () => mac, turnPage: () => assert.fail('must not page') });
  const down = (props = {}) => {
    const e = new Event('pointerdown', { cancelable: true });
    Object.assign(e, { pointerType: 'mouse', button: 0 }, props);
    doc.dispatchEvent(e);
    assert.equal(e.defaultPrevented, false);
  };
  down(); assert.equal(focusCalls, 1);
  down(); assert.equal(focusCalls, 1);
  focused = false; doc.defaultView.dispatchEvent(new Event('blur'));
  down(); assert.equal(focusCalls, 2);
  focused = false;
  down({ pointerType: 'touch' }); down({ button: 2 });
  down({ composedPath: () => [{ matches: () => true }] });
  enabled = false; down(); enabled = true; mac = false; down();
  assert.equal(focusCalls, 2);
  mac = true; controller.destroy(); down(); assert.equal(focusCalls, 2);
});

test('dragging a vertical page follows its printed direction', () => {
  assert.equal(desktopDragDirection(90, 4, 'vertical-rl'), 1);
  assert.equal(desktopDragDirection(-90, 4, 'vertical-rl'), -1);
  assert.equal(desktopDragDirection(3, -90, 'vertical-rl'), 0);
  assert.equal(desktopDragDirection(90, 4, 'vertical-lr'), -1);
});
