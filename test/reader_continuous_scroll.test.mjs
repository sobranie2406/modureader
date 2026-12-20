import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const source = await readFile(new URL('../assets/foliate-js/src/continuous-section-window.js', import.meta.url), 'utf8');
const {ContinuousSectionWindow} = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const pause = () => new Promise(r => setTimeout(r, 160));

function fixture(chapterHeight = 120) {
  const nodes = [], loaded = [], unloaded = [], activated = [];
  const heights = new Map();
  let scroll = 0, fail = -1, releases;
  const container = {style:{}, clientHeight:600, getBoundingClientRect:()=>({top:0}),
    ownerDocument:{createElement:()=>element(null)}, append:e=>nodes.push(e),
    get scrollHeight(){return ordered().reduce((h,e)=>h+height(e),0)},
    get scrollTop(){return scroll},set scrollTop(v){scroll=Math.max(0,Math.min(v,this.scrollHeight-this.clientHeight))}};
  const height = e => e.style.display === 'none' || e.style.position === 'absolute' ? 0 : e.index == null ? parseFloat(e.style.height)||0 : heights.get(e.index)??chapterHeight;
  const ordered = () => nodes.filter(e=>!e.removed).sort((a,b)=>(Number(a.style.order)||0)-(Number(b.style.order)||0));
  function element(index) {return {index,style:{},removed:false,remove(){this.removed=true},
    getBoundingClientRect(){let y=0;for(const e of ordered()){if(e===this)break;y+=height(e)}return {top:y-scroll,height:height(this)}}};}
  const sections=Array.from({length:40},(_,index)=>({size:100,
    async load(){loaded.push(index);if(index===fail)throw Error('fixture load failed');return `blob:${index}`},
    unload(){unloaded.push(index)}}));
  sections[4].linear='no';
  const window=new ContinuousSectionWindow({container,sections,
    async create(index){if(releases)await releases;const el=element(index);el.style.position='absolute';container.append(el);
      return {element:el,document:{getSelection:()=>null},destroy(){this.destroyed=true}}},
    activate:e=>activated.push(e.index)});
  const go=index=>window.goTo(index,0,false,()=>{container.scrollTop=window.top(window.current)});
  return {window,container,loaded,unloaded,activated,go,setFail:i=>fail=i,
    setHeight:(index,value)=>heights.set(index,value),
    block:promise=>releases=promise};
}

const deferred = () => {
  let resolve;
  const promise = new Promise(r => resolve = r);
  return { promise, resolve };
};

test('automatic scrolling crosses chapters without line snapping and stops at the book end', async () => {
  const f=fixture(1000);let aligned=0;f.window.alignScroll=()=>{aligned++;return 0};
  try {
    await f.go(0);
    for(let n=0;n<500;n++) {
      if(await f.window.autoScrollBy(100)==='end')break;
      assert.ok(f.window.entries.size<=9);
    }
    assert.equal(aligned,0);
    assert.equal(f.window.current.index,39);
    assert.equal(await f.window.autoScrollBy(1),'end');
    const last=f.window.ordered.at(-1);
    assert.equal(f.container.scrollTop,f.window.top(last)+1000-600);
    assert.ok(!f.loaded.includes(4),'non-linear sections remain skipped');
  } finally {f.window.destroy()}
});

test('short chapters fill a viewport without skipping visible chapters or discarding pending distance',async()=>{
  const f=fixture(50);let ended=false;
  try{
    await f.go(0);
    for(let n=0;n<60;n++){
      const result=await f.window.autoScrollBy(100);
      const ordered=f.window.ordered;
      for(let i=1;i<ordered.length;i++)assert.equal(ordered[i].index,f.window.adjacent(ordered[i-1].index,1));
      assert.ok(ordered.length<=f.window.maxViews*4);
      if(result==='end'){ended=true;break}
    }
    assert.equal(ended,true);
    const last=f.window.ordered.at(-1);assert.equal(last.index,39);
    assert.equal(f.container.scrollTop,f.window.top(last)+50-600);
  }finally{f.window.destroy()}
});

test('loading a trailing chapter does not write scrollTop during a fling', async()=>{
  const f=fixture(1200);
  try {
    await f.go(0);
    f.container.scrollTop=60;
    f.window.track();
    const doc=f.window.current.view.document;
    f.window.rememberText({startContainer:{ownerDocument:doc},getBoundingClientRect:()=>({top:100})});
    const prop=Object.getOwnPropertyDescriptor(f.container,'scrollTop');
    let writes=0;
    Object.defineProperty(f.container,'scrollTop',{...prop,set(y){writes++;prop.set.call(this,y)}});
    await f.window.ensure(1,true);
    f.window.resize();
    assert.equal(writes,0);
  } finally {f.window.destroy()}
});

test('late image/font height changes preserve the live text anchor plus intervening scrolling',async()=>{
  const f=fixture(3000);let lineTop=1000;
  try{
    await f.go(0);await f.window.autoScrollBy(100);
    const doc=f.window.current.view.document;
    f.window.rememberText({startContainer:{ownerDocument:doc},getBoundingClientRect:()=>({top:lineTop})});
    await f.window.autoScrollBy(25);
    const visibleY=lineTop-f.container.scrollTop;
    lineTop+=200;f.setHeight(0,3200);f.window.resize();
    assert.equal(lineTop-f.container.scrollTop,visibleY);
    lineTop-=150;f.setHeight(0,3050);f.window.resize();
    assert.equal(lineTop-f.container.scrollTop,visibleY);
  }finally{f.window.destroy()}
});

test('automatic scrolling cancelled during chapter preparation does not move after loading', async () => {
  const f=fixture(1000),gate=deferred();let active=true;
  try {
    await f.go(0);clearTimeout(f.window.timer);f.window.timer=null;
    f.block(gate.promise);
    const before=f.container.scrollTop,pending=f.window.autoScrollBy(500,()=>active);
    active=false;gate.resolve();
    assert.equal(await pending,'inactive');assert.equal(f.container.scrollTop,before);
  } finally {gate.resolve();f.window.destroy()}
});

test('line alignment runs after loading adjacent content and keeps document endpoints reachable', async () => {
  const f = fixture(1000), calls = [];
  f.window.alignScroll = (target, current) => {
    calls.push({ target, current, loaded: [...f.loaded] });
    return target - 12;
  };
  try {
    await f.go(0);
    await f.window.scrollBy(600);
    assert.equal(calls.length, 1);
    assert.ok(calls[0].loaded.includes(1), 'next chapter is ready before measuring lines');
    assert.equal(f.container.scrollTop, 588);
    await f.window.scrollBy(-1000);
    assert.equal(f.container.scrollTop, 0);
    assert.equal(calls.length, 1, 'the first screen is not pulled away from the start');
    await f.go(39);
    await f.window.scrollBy(10000);
    const last = f.window.ordered.at(-1);
    assert.equal(f.container.scrollTop,
      f.window.top(last) + last.view.element.getBoundingClientRect().height - f.container.clientHeight);
    assert.equal(calls.length, 1, 'the final screen remains reachable without repeated backoff');
  } finally { f.window.destroy(); }
});
async function promptly(promise) {
  let timer;
  try {
    return await Promise.race([promise, new Promise((_, reject) => {
      timer = setTimeout(() => reject(Error('Foreground blocked by prefetch')), 500);
    })]);
  } finally { clearTimeout(timer); }
}

test('cached and uncached foreground jumps do not wait for background iframe fonts', async () => {
  const f = fixture(3000), gate = deferred(), started = deferred();
  const create = f.window.create;
  f.window.create = async (index, src) => {
    if (index === 3) { started.resolve(); await gate.promise; }
    return create(index, src);
  };
  let background;
  try {
    await f.go(2); clearTimeout(f.window.timer); f.window.timer = null;
    background = f.window.ensure(3);
    await started.promise;
    await promptly(f.go(2));
    await promptly(f.go(25));
    assert.equal(f.window.current.index, 25);
    gate.resolve(); await background;
    assert.equal(f.window.entries.has(3), false, 'discard a late, now unrelated chapter');
    assert.equal(f.window.current.index, 25, 'prefetch cannot move the reader or TTS cursor');
    assert.equal(f.unloaded.filter(i => i === 3).length, 1);
  } finally { gate.resolve(); await background; f.window.destroy(); }
});

test('foreground promotes a pending preload and never duplicates resource loads', async () => {
  const f = fixture(3000), gate = deferred(), started = deferred();
  const create = f.window.create;
  f.window.create = async (index, src) => {
    if (index === 3) { started.resolve(); await gate.promise; }
    return create(index, src);
  };
  try {
    await f.go(2); clearTimeout(f.window.timer); f.window.timer = null;
    const background = f.window.ensure(3);
    await started.promise;
    const foreground = f.window.ensure(3, true);
    assert.equal(background, foreground);
    gate.resolve(); await foreground;
    assert.equal(f.loaded.filter(i => i === 3).length, 1);
  } finally { gate.resolve(); f.window.destroy(); }
});

test('jump during a slow warm-up starts preloading around the new chapter', async () => {
  const f = fixture(3000), gate = deferred(), started = deferred();
  const create = f.window.create;
  f.window.create = async (index, src) => {
    if (index === 3) { started.resolve(); await gate.promise; }
    return create(index, src);
  };
  try {
    await f.go(2);
    await started.promise;
    assert.equal(f.window.warming, true);
    await promptly(f.go(25));
    gate.resolve(); await pause();
    assert.equal(f.window.current.index, 25);
    assert.ok(f.window.entries.has(24));
    assert.ok(f.window.entries.has(26));
    assert.equal(f.window.entries.has(3), false);
  } finally { gate.resolve(); f.window.destroy(); }
});

test('resource acquisition stays serial and queued foreground precedes speculation', async () => {
  const f = fixture(3000), gate = deferred(), started = deferred();
  let active = 0, peak = 0;
  const order = [];
  for (const [index, section] of f.window.sections.entries()) {
    const load = section.load;
    section.load = async () => {
      active++; peak = Math.max(peak, active); order.push(index);
      try {
        if (index === 3) { started.resolve(); await gate.promise; }
        return await load();
      } finally { active--; }
    };
  }
  try {
    await f.go(2); clearTimeout(f.window.timer); f.window.timer = null;
    const background = f.window.ensure(3);
    await started.promise;
    const previous = f.window.ensure(1);
    const foreground = f.window.ensure(25, true);
    gate.resolve();
    await Promise.all([background, previous, foreground]);
    assert.deepEqual(order, [2, 3, 25, 1]);
    assert.equal(peak, 1);
  } finally { gate.resolve(); f.window.destroy(); }
});

test('closing drops queued loads and releases a late iframe exactly once', async () => {
  const f = fixture(3000), gate = deferred(), started = deferred();
  const load = f.window.sections[3].load;
  f.window.sections[3].load = async () => {
    started.resolve(); await gate.promise; return load();
  };
  await f.go(2); clearTimeout(f.window.timer); f.window.timer = null;
  const background = f.window.ensure(3);
  await started.promise;
  const queued = f.window.ensure(1);
  f.window.destroy(); gate.resolve();
  await Promise.all([background, queued]);
  assert.deepEqual(f.loaded, [2, 3]);
  assert.deepEqual(f.unloaded, [2, 3]);
  assert.equal(f.window.pending.size, 0);
});
test('short chapters warm a bounded contiguous window, preserve anchor, then stop',async()=>{
  const f=fixture();try {
    await f.go(2);await pause();
    assert.equal(f.window.current.index,2);
    assert.equal(f.container.scrollTop,240);
    assert.equal(f.window.entries.size,9);
    assert.deepEqual(f.window.ordered.map(e=>e.index),[0,1,2,3,5,6,7,8,9]);
    assert.deepEqual(f.activated,[2],'prefetch cannot activate reading, translation or speech');
    const count=f.loaded.length;await pause();assert.equal(f.loaded.length,count);
  }finally{f.window.destroy()}
  assert.equal(f.loaded.length,f.unloaded.length);
});
test('scroll window advances and reverses without gaps or losing the active anchor',async()=>{
  const f=fixture();try {
    await f.go(2);await pause();
    for(const direction of [1,1,1,-1,-1,-1]){
      f.container.scrollTop+=direction*300;f.window.track();
      const active=f.window.current.index;const y=f.window.top(f.window.current)-f.container.scrollTop;
      await pause();assert.equal(f.window.current.index,active);
      assert.equal(f.window.top(f.window.current)-f.container.scrollTop,y);
      const list=f.window.ordered;assert.ok(list.length<=9);
      for(let n=1;n<list.length;n++)assert.equal(f.window.adjacent(list[n-1].index,1),list[n].index);
    }
  }finally{f.window.destroy()}
});
test('distant jumps retain but hide the speaking document; it can be restored without reload',async()=>{
  const f=fixture();try {
    await f.go(2);await pause();const voice=f.window.current;f.window.pinned=2;
    await f.go(25);assert.equal(voice.detached,true);assert.equal(voice.view.destroyed,undefined);
    f.window.select(voice);assert.equal(voice.detached,false);assert.equal(f.window.current,voice);
    assert.equal(f.loaded.filter(i=>i===2).length,1);
  }finally{f.window.destroy()}
});
test('equal-distance neighbors cannot evict each other in an idle warm loop',async()=>{
  const f=fixture();try {
    await f.go(5);await pause();
    const count=f.loaded.length;
    for(let i=0;i<4;i++){f.window.track();await pause()}
    assert.equal(f.loaded.length,count);
  }finally{f.window.destroy()}
});
test('long chapters preload both neighbors before scrolling near the boundary',async()=>{
  const f=fixture(3000);try {
    await f.go(2);await pause();
    assert.deepEqual(f.window.ordered.map(e=>e.index),[1,2,3]);
    assert.deepEqual(f.activated,[2]);
    assert.equal(f.window.top(f.window.current)-f.container.scrollTop,0);
    const count=f.loaded.length;await pause();assert.equal(f.loaded.length,count);
  }finally{f.window.destroy()}
});
test('cached next chapter just outside the viewport advances exactly one 80% step',async()=>{
  const f=fixture(3000);try {
    await f.go(2);await pause();
    for(const hiddenBy of [0,1,20]) {
      f.container.scrollTop=f.window.top(f.window.entries.get(3))-f.container.clientHeight-hiddenBy;
      f.window.track();const origin=f.window.current;
      const offset=f.window.top(origin)-f.container.scrollTop;
      await f.window.scrollBy(480);
      assert.equal(offset-(f.window.top(origin)-f.container.scrollTop),480);
    }
  }finally{f.window.destroy()}
});
test('uncached forward and backward boundaries prepare content before one scroll step',async()=>{
  for(const dir of [1,-1]) {
    const f=fixture(3000);try {
      await f.go(2); // do not wait for speculative preparation
      const origin=f.window.current;
      if(dir>0)f.container.scrollTop=2400;
      const offset=f.window.top(origin)-f.container.scrollTop;
      await f.window.scrollBy(dir*480);
      assert.equal(offset-(f.window.top(origin)-f.container.scrollTop),dir*480);
      assert.equal(f.loaded.filter(i=>i===2+dir).length,1);
    }finally{f.window.destroy()}
  }
});
test('scrolling back to a detached speaking chapter restores it without reload',async()=>{
  const f=fixture(3000);try {
    await f.go(3);const speaking=f.window.current;f.window.pinned=3;
    await f.go(0);assert.equal(speaking.detached,true);
    await f.window.ensure(1);await f.window.ensure(2);await f.window.ensure(3);
    assert.equal(speaking.detached,false);
    assert.equal(f.loaded.filter(i=>i===3).length,1);
    assert.equal(speaking.view.destroyed,undefined);
    assert.deepEqual(f.window.ordered.map(e=>e.index),[0,1,2,3]);
  }finally{f.window.destroy()}
});
test('foreground load failure retains the readable chapter and allows a retry',async()=>{
  const f=fixture();try {
    await f.go(2);f.setFail(25);await assert.rejects(f.go(25),/load failed/);
    assert.equal(f.window.current.index,2);assert.equal(f.window.busy,false);
    f.setFail(-1);await f.go(25);assert.equal(f.window.current.index,25);
  }finally{f.window.destroy()}
});
test('closing during preparation releases late resources and cannot revive documents',async()=>{
  const f=fixture();let release;f.block(new Promise(r=>release=r));const pending=f.go(2);
  await new Promise(r=>setImmediate(r));f.window.destroy();release();await pending;
  assert.equal(f.window.current,null);assert.equal(f.window.entries.size,0);
  assert.deepEqual(f.unloaded,[2]);assert.deepEqual(f.activated,[]);
});

test('continuous TTS pins its chapter rather than reinitializing from the viewport',async()=>{
  const code=await readFile(new URL('../assets/foliate-js/src/tts-navigation.js',import.meta.url),'utf8');
  const {TtsNavigator}=await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);
  let visual=0, cursor=0;const docs=[{},{},{}];const calls=[];
  const view={book:{sections:[{},{},{}]},renderer:{continuous:true,
    getContents:()=>[{index:visual,doc:docs[visual]}],goTo:async({index})=>{visual=index},pinTtsSection(){}},
    initTTS(_,{force=false}={}){if(this.tts&&!force)return;const index=visual;cursor=-1;
      this.tts={doc:docs[index],sectionIndex:index,start:()=>{cursor=0;return `title ${index}`},
        next:()=>++cursor===1?`body ${index}`:'',prev:()=>'',end:()=>`body ${index}`};calls.push(index)}};
  const nav=new TtsNavigator(()=>view);
  assert.equal(await nav.start(),'title 0');visual=2;
  assert.equal(await nav.move(1),'body 0');assert.deepEqual(calls,[0]);
  assert.equal(await nav.move(1),'title 1');assert.deepEqual(calls,[0,1]);
  assert.equal(await nav.move(1),'body 1');
  assert.equal(await nav.move(1),'title 2');
  assert.equal(await nav.move(1),'body 2');assert.equal(await nav.move(1),'');
});
