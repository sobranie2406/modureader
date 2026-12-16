import assert from 'node:assert/strict';
import {getEventListeners} from 'node:events';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import vm from 'node:vm';
import {Worker as Thread} from 'node:worker_threads';

const bootstrap = await readFile(new URL('../assets/plugin-runtime/runtime.js', import.meta.url), 'utf8');

// Use real, separately scheduled workers so termination tests cannot hang the
// test runner. This browser-shaped adapter does not emulate or verify CSP.
const workerHost = `
  const {parentPort, workerData} = require('node:worker_threads');
  const vm = require('node:vm');
  const scope = {postMessage: value => parentPort.postMessage(value), setTimeout, clearTimeout};
  scope.self = scope;
  for (const name of ['fetch','XMLHttpRequest','WebSocket','EventSource','importScripts','Worker','SharedWorker','indexedDB','caches'])
    scope[name] = () => { throw new Error('Unmediated API reached'); };
  vm.createContext(scope);
  new vm.Script(workerData).runInContext(scope);
  parentPort.on('message', data => {
    Promise.resolve(scope.onmessage?.({data})).catch(() => parentPort.postMessage({kind:'error'}));
  });
  parentPort.postMessage({runtimeReady:true});
`;

function fixture({workerAvailable = true, bridgeReady = true, onCall = async () => ({value: null})} = {}) {
  const blobs = new Map(), workers = [], messages = [];
  const events = new EventTarget(), readyEvent = 'flutterInAppWebViewPlatformReady';
  let next = 0, complete;
  const result = new Promise(resolve => { complete = resolve; });
  class BrowserBlob {
    constructor(parts) { this.source = parts.join(''); }
  }
  class BrowserWorker {
    constructor(url) {
      assert.ok(blobs.has(url), 'the worker Blob must exist when construction starts');
      this.thread = new Thread(workerHost, {eval: true, workerData: blobs.get(url).source});
      this.sent = [];
      this.finished = new Promise(resolve => this.thread.once('exit', resolve));
      this.ready = new Promise(resolve => {
        this.thread.on('message', value => {
          if (value.runtimeReady) resolve();
          else this.onmessage?.({data: value});
        });
      });
      this.thread.on('error', error => this.onerror?.(error));
      workers.push(this);
    }
    postMessage(value) { this.sent.push(value); this.thread.postMessage(value); }
    terminate() { this.terminated = true; void this.thread.terminate(); }
  }
  const host = {
    addEventListener: events.addEventListener.bind(events),
    removeEventListener: events.removeEventListener.bind(events),
    setTimeout, clearTimeout,
    Blob: BrowserBlob,
    Worker: workerAvailable ? BrowserWorker : undefined,
    URL: {
      createObjectURL(blob) {
        const url = `blob:plugin-test/${++next}`;
        blobs.set(url, blob);
        return url;
      },
      revokeObjectURL: url => blobs.delete(url),
    },
    flutter_inappwebview: {
      async callHandler(handler, text) {
        assert.equal(handler, 'host-only-handler');
        const value = JSON.parse(text);
        messages.push(value);
        if (value.kind === 'call') return onCall(value);
        // Console lines are diagnostics that arrive before the outcome; they
        // must not be mistaken for the result the test is waiting on.
        if (value.kind === 'log') return null;
        complete(value);
        return null;
      },
    },
  };
  const nativeBridge = host.flutter_inappwebview;
  if (!bridgeReady) host.flutter_inappwebview = undefined;
  host.window = host;
  vm.createContext(host);
  new vm.Script(bootstrap).runInContext(host);
  return {
    host, messages, workers, blobs, result,
    start(source, input = {}, options = {}) {
      host.moduPluginStart({source, input, handler: 'host-only-handler', ...options});
    },
    readyBridge({emitEvent = true} = {}) {
      host.flutter_inappwebview = nativeBridge;
      if (emitEvent) events.dispatchEvent(new Event(readyEvent));
    },
    signalReady() { events.dispatchEvent(new Event(readyEvent)); },
    get readyListeners() { return getEventListeners(events, readyEvent).length; },
    async dispose() {
      host.moduPluginStop();
      await Promise.all(workers.map(worker => worker.finished));
    },
  };
}

async function within(promise, milliseconds = 3000) {
  let timer;
  try {
    return await Promise.race([promise, new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error('Worker did not finish')), milliseconds);
    })]);
  } finally { clearTimeout(timer); }
}

test('text and HTML-looking plugin source remain in the worker, without DOM or native bridge', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start(`
    const text = '</script><script>window.escaped=true</script>';
    return {title: input.selection, text, isolated:
      typeof window === 'undefined' && typeof document === 'undefined' &&
      typeof flutter_inappwebview === 'undefined'};
  `, {selection: '例句'});
  const message = await within(f.result);
  assert.equal(message.kind, 'result');
  assert.equal(message.value.title, '例句');
  assert.equal(message.value.text, '</script><script>window.escaped=true</script>');
  assert.equal(message.value.isolated, true);
  assert.equal(f.host.escaped, undefined);
  assert.equal(f.workers.length, 1);
  assert.equal(f.workers[0].terminated, true);
  assert.equal(f.blobs.size, 0);
});

test('only frozen, named host API methods are exposed and direct network/storage constructors reject', async t => {
  const f = fixture({onCall: async message => ({value: message.method})});
  t.after(() => f.dispose());
  f.start(`
    const blocked = [];
    for (const name of ['fetch','XMLHttpRequest','WebSocket','EventSource','importScripts','Worker','SharedWorker','indexedDB','caches']) {
      try { self[name](); } catch (_) { blocked.push(name); }
      if (Object.getOwnPropertyDescriptor(self,name).writable) throw new Error('Mutable API');
    }
    const methods = [await modu.http.get({url:'https://example.com'}),
      await modu.http.request({method:'GET',path:'/test'}),
      await modu.library.list({limit:1}), await modu.notes.save({text:'note'}),
      await modu.reading.position(), await modu.reading.applyPosition({revision:'1',page:7}),
      await modu.reader.publishMarks({revision:'1',marks:[]}),
      await modu.articles.capture(),
      await modu.privateLibrary.open(), await modu.privateLibrary.state(),
      await modu.privateLibrary.updateOptions({privateOnly:true}),
      await modu.privateLibrary.selectBooks({private:false}),
      await modu.privateLibrary.setPrivate({bookIds:[2],private:true}),
      await modu.privateLibrary.lock()];
    return {blocked, methods, keys:Object.keys(modu), reader:Object.keys(modu.reader),
      frozen:Object.isFrozen(modu) && Object.isFrozen(modu.reader)};
  `);
  const message = await within(f.result);
  assert.equal(message.kind, 'result');
  assert.equal(message.value.blocked.length, 9);
  assert.deepEqual(message.value.methods,
    ['http.get','http.request','library.list','notes.save','reading.position',
      'reading.applyPosition','reader.publishMarks','articles.capture','privateLibrary.open',
      'privateLibrary.state','privateLibrary.updateOptions','privateLibrary.selectBooks',
      'privateLibrary.setPrivate','privateLibrary.lock']);
  assert.deepEqual(message.value.keys, [
    'http','library','books','notes','reading','reader','search','knowledge','dictionary',
    'ai','translate','tts','clipboard','share','ui','open','storage','permissions',
    'articles','privateLibrary'
  ]);
  assert.deepEqual(message.value.reader, ['publishMarks']);
  assert.equal(message.value.frozen, true);
  assert.deepEqual(f.messages.filter(message => message.kind === 'call').map(message => message.id),
    message.value.methods.map((_, index) => index + 1));
});

for (const kind of ['result', 'request']) test(`oversized ${kind} is stopped before reaching the native bridge`, async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start(kind === 'result'
    ? `return {text:'x'.repeat(65537)};`
    : `return await modu.http.get({url:'x'.repeat(65537)});`);
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.messages.length, 1);
  assert.equal(f.workers[0].terminated, true);
});

test('normal messages are bounded by UTF8 bytes as well as character count', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start(`return {text:'汉'.repeat(23000)};`);
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.messages.length, 1);
});

test('native article profile carries escaped large Markdown across the same worker bridge', async t => {
  const f = fixture(); t.after(() => f.dispose());
  const html = '<'.repeat(2 * 1024 * 1024);
  f.start(`if(input.html.length!==2097152)throw new Error();
    return {title:'Article',markdown:'x\\n'.repeat(262144)};`, {html}, {maxMessageBytes:4194304});
  const message = await within(f.result);
  assert.equal(message.kind, 'result');
  assert.equal(Buffer.byteLength(message.value.markdown), 512 * 1024);
  assert.ok(Buffer.byteLength(JSON.stringify(message)) > 512 * 1024);
});

test('article wire limit is bounded independently of raw field length', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start(`return {title:'Article',markdown:'\\u0000'.repeat(750000)};`, {}, {maxMessageBytes:4194304});
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.messages.length, 1);
});

test('article message budget survives delayed Android-style bridge readiness', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.start(`return {title:'Article',markdown:'x'.repeat(70000)};`, {}, {maxMessageBytes:4194304});
  f.readyBridge({emitEvent:false});
  const message = await within(f.result);
  assert.equal(message.kind, 'result');
  assert.equal(message.value.markdown.length, 70000);
  assert.equal(f.readyListeners, 0);
});

test('unknown native limits and forged worker limits cannot enlarge ordinary messages', async t => {
  for (const trusted of [undefined, 8 * 1024 * 1024]) {
    const f = fixture(); t.after(() => f.dispose());
    f.start(`self.postMessage({kind:'result',value:{text:'x'.repeat(70000)},maxMessageBytes:4194304});
      await new Promise(()=>{});`, {}, {maxMessageBytes:trusted});
    assert.deepEqual(await within(f.result), {kind:'error'});
  }
});

test('a forged worker message flood is bounded even when package code bypasses its API', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start(`
    for(let i=0;i<100;i++) self.postMessage({kind:'call',id:i,method:'unknown',arguments:{}});
    await new Promise(() => {});
  `);
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.messages.filter(message => message.kind === 'call').length, 40);
  assert.equal(f.workers[0].terminated, true);
});

test('an infinite loop is terminated without blocking the host or leaving a worker alive', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('while(true) {}');
  await within(f.workers[0].ready);
  assert.equal(f.blobs.size, 1, 'retain the Blob URL until the worker stops');
  f.host.moduPluginStop();
  await within(f.workers[0].finished);
  assert.equal(f.workers[0].terminated, true);
  assert.equal(f.blobs.size, 0);
  assert.deepEqual(f.messages, []);
});

test('a host response arriving after cancellation cannot revive or message the stopped worker', async t => {
  let release, called;
  const waiting = new Promise(resolve => { release = resolve; });
  const entered = new Promise(resolve => { called = resolve; });
  const f = fixture({onCall: async () => { called(); return waiting; }});
  t.after(() => f.dispose());
  f.start(`const value = await modu.library.list({}); return {text:String(value)};`);
  await within(entered);
  f.host.moduPluginStop();
  release({value:'late response'});
  await within(f.workers[0].finished);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(f.workers[0].sent.length, 1, 'only the initial input reached the worker');
  assert.equal(f.messages.length, 1);
  assert.equal(f.messages[0].kind, 'call');
});

test('host failures expose a fixed error rather than native exception details', async t => {
  const f = fixture({onCall: async () => { throw new Error('secret-native-error'); }});
  t.after(() => f.dispose());
  f.start(`
    try { await modu.library.list({}); }
    catch(error) { return {text:error.message}; }
  `);
  const message = await within(f.result);
  assert.equal(message.kind, 'result');
  assert.equal(message.value.text, 'Plugin request failed');
  assert.equal(JSON.stringify(f.messages).includes('secret-native-error'), false);
});

test('invalid plugin source reports failure and releases its worker', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('return {');
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.workers[0].terminated, true);
});

test('missing Worker fails closed without evaluating package code in the host', async t => {
  const f = fixture({workerAvailable:false}); t.after(() => f.dispose());
  f.start('window.escaped = true;');
  assert.deepEqual(await within(f.result), {kind:'error'});
  assert.equal(f.host.escaped, undefined);
  assert.equal(f.workers.length, 0);
});

test('an older WebView can deliver its native bridge after startup without losing or repeating input', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.start('return {text:input.selection};', {selection:'delayed bridge'});
  assert.equal(f.workers.length, 0);
  assert.equal(f.readyListeners, 1);
  f.readyBridge();
  const message = await within(f.result);
  assert.deepEqual(message, {kind:'result',value:{text:'delayed bridge'}});
  assert.equal(f.readyListeners, 0);
  f.readyBridge();
  assert.equal(f.workers.length, 1);
  assert.equal(f.messages.length, 1);
});

test('stopping while the native bridge is pending removes its listener and ignores late readiness', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.start('return {text:"must not run"};');
  assert.equal(f.readyListeners, 1);
  f.host.moduPluginStop();
  assert.equal(f.readyListeners, 0);
  f.readyBridge();
  f.start('return {text:"must not restart"};');
  assert.equal(f.workers.length, 0);
  assert.equal(f.blobs.size, 0);
  assert.deepEqual(f.messages, []);
});

test('an early ready event cannot strand a bridge injected later without another event', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.signalReady();
  assert.equal(f.host.moduPluginStart({source:'return {text:input.selection};',
    input:{selection:'late bridge'}, handler:'host-only-handler'}), 'waiting_bridge');
  f.readyBridge({emitEvent:false});
  assert.deepEqual(await within(f.result), {kind:'result',value:{text:'late bridge'}});
  assert.equal(f.workers.length, 1);
  assert.equal(f.readyListeners, 0);
  assert.equal(f.blobs.size, 0);
});

test('polling and a simultaneous ready event start only one worker', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.start('return {text:"once"};');
  f.signalReady();
  f.readyBridge();
  assert.deepEqual(await within(f.result), {kind:'result',value:{text:'once'}});
  await new Promise(resolve => setTimeout(resolve, 80));
  assert.equal(f.workers.length, 1);
  assert.equal(f.messages.length, 1);
});

test('stopping cancels bridge polling even when late injection has no ready event', async t => {
  const f = fixture({bridgeReady:false}); t.after(() => f.dispose());
  f.start('return {text:"must not run"};');
  f.host.moduPluginStop();
  f.readyBridge({emitEvent:false});
  await new Promise(resolve => setTimeout(resolve, 80));
  assert.equal(f.workers.length, 0);
  assert.equal(f.readyListeners, 0);
  assert.deepEqual(f.messages, []);
});

test('console output is forwarded as diagnostics, not protocol traffic', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('console.log("hello", {a:1}); console.error("bad"); return {text:"ok"};', {}, {captureDiagnostics:true});
  const result = await within(f.result);
  assert.equal(result.kind, 'result');
  const logs = f.messages.filter(message => message.kind === 'log');
  assert.deepEqual(logs.map(message => message.level), ['log', 'error']);
  assert.match(logs[0].text, /hello \{"a":1\}/);
  assert.equal(logs[1].text, 'bad');
});

test('console cannot be used to escape the message budget or flood the bridge', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('for (let i = 0; i < 500; i++) console.log("x" + i); return {text:"ok"};', {}, {captureDiagnostics:true});
  const result = await within(f.result);
  assert.equal(result.kind, 'result');
  const logs = f.messages.filter(message => message.kind === 'log');
  // The worker caps itself at 100 lines and the host keeps its own cap, so a
  // loop cannot turn into unbounded native traffic.
  assert.ok(logs.length <= 100, 'expected at most 100 forwarded lines');
});

test('a thrown error reports its name and message alongside the code', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('throw new TypeError("bad input");', {}, {captureDiagnostics:true});
  const message = await within(f.result);
  assert.equal(message.kind, 'error');
  assert.equal(message.code, 'execution');
  assert.match(message.detail, /TypeError: bad input/);
});

test('ordinary runs do not forward script output or raw error details', async t => {
  const f = fixture(); t.after(() => f.dispose());
  f.start('console.log("private text"); throw new Error("private text");');
  assert.deepEqual(await within(f.result), {kind:'error', code:'execution'});
  assert.equal(f.messages.length, 1);
});

test('a host failure keeps its code and does not become a script error', async t => {
  const f = fixture({onCall: async () => ({error: 'nope', code: 'denied'})});
  t.after(() => f.dispose());
  f.start('await modu.clipboard.write({text:"x"}); return {};', {}, {captureDiagnostics:true});
  const message = await within(f.result);
  assert.equal(message.code, 'denied');
  assert.match(message.detail, /Plugin request failed/);
});

const quizSource = await readFile(new URL('../docs/reading-quiz/package/main.js', import.meta.url),'utf8');
async function quizSession(t, {answers=[], confirms=[], actionId='quiz', data={}, bad=false, denied=false, brief=false}={}) {
  const calls=[], storage=data, shared=[];
  const f=fixture({onCall:async ({method, arguments:args})=>{
    calls.push(method);
    switch (method) {
      case 'permissions.status': return {value:{granted:[]}};
      case 'permissions.request': return {value:{granted:denied ? [] : args.capabilities}};
      case 'storage.list': return {value:Object.keys(storage).map(name=>({name}))};
      case 'storage.read': return {value:{text:storage[args.name]}};
      case 'storage.write': storage[args.name]=args.text; return {value:{written:true}};
      case 'books.segments': return {value:{text:'海水含盐，海水有咸味。',href:'ch1',offsetBase:150}};
      case 'ui.select': return {value:{selected:args.options[answers.shift()]??null}};
      case 'ui.confirm': return {value:{confirmed:confirms.shift()??true}};
      case 'ui.prompt': return {value:{text:'盐'}};
      case 'ai.complete': {
        const {avoid, answer}=JSON.parse(args.prompt);
        const q=answer ? {ok:true,feedback:'已覆盖要点'} :
          {question:avoid?'为什么海水是咸的？':'海水中含有什么？',
          options:['盐','糖','牛奶','咖啡'],correct:brief?'盐':0,
          explanation:'海水含盐',quote:bad?'未读内容':'海水含盐',topic:'海水的成分'};
        if(args.system.includes('questions')) return {value:{text:JSON.stringify({
          summary:'章节要点',questions:[q,{...q,question:'水中有哪些物质？'},{...q,correct:'盐'}]
        })}};
        return {value:{text:JSON.stringify(q)}};
      }
      case 'share.text': shared.push(args.text); return {value:{shared:true}};
      default: throw Error(method);
    }
  }});
  t.after(()=>f.dispose());
  f.start(quizSource,{book:{id:7},selection:'海水含盐',actionId});
  const out=await within(f.result);
  assert.equal(out.kind,'result',JSON.stringify(out));
  return {out:out.value.text,calls,storage,shared,records:JSON.parse(storage['quiz-7-1.json']||'[]')};
}
test('quiz: consent precedes AI, retries retain original reasons and corrections',async t=>{
  const result=await quizSession(t,{answers:[0,2,1,1,0,4,1,1,0,0]});
  assert.equal(result.calls.filter(m=>m==='ai.complete').length,2,result.out);
  const [r]=result.records;
  assert.equal(r.first.ok,false);
  assert.equal(r.reason,'概念混淆');
  assert.equal(r.corrected,true);
  assert.notEqual(r.first.question,r.retries[0].question);
  assert.equal(r.retries[0].ok,true);
  assert.ok(result.calls.indexOf('ui.confirm')<result.calls.indexOf('ai.complete'));
  assert.ok(result.calls.length>16);
  const review=await quizSession(t,{actionId:'review',data:result.storage,answers:[0]});
  assert.match(review.out,/订正/);
  assert.ok(!review.calls.includes('ai.complete'));
  const exported=await quizSession(t,{actionId:'review',data:result.storage,answers:[4,1]});
  assert.match(exported.shared[0],/概念混淆/);
});
test('quiz: untrusted quotes, cancellation, rejected grants and accidental answers',async t=>{
  for(const params of [{denied:true},{answers:[0],confirms:[false]}]) {
    const r=await quizSession(t,params);
    assert.ok(!r.calls.includes('ai.complete') && !r.calls.includes('storage.write'));
  }
  const bad=await quizSession(t,{bad:true,answers:[0]});
  assert.equal(bad.records.length,0);
  assert.match(bad.out,/引用/);
  const erased=await quizSession(t,{answers:[0,3,0,2]});
  assert.deepEqual(erased.records,[]);
  assert.equal(erased.calls.filter(m=>m==='storage.write').length,2);
});
test('quiz: selection short answer uses selected text only and retries stop after three',async t=>{
  const brief=await quizSession(t,{actionId:'selected',brief:true,answers:[1]});
  assert.equal(brief.records[0].first.ok,true);
  assert.equal(brief.calls.includes('books.segments'),false);
  const retry=await quizSession(t,{answers:[0,2,0,0,2,0,0,2,0,0,2,0]});
  assert.equal(retry.records[0].retries.length,3);
  assert.equal(retry.calls.filter(m=>m==='ai.complete').length,1);
});

test('quiz: chapter summary and mixed questions save each answer',async t=>{
  const r=await quizSession(t,{actionId:'chapter',answers:[3,0,0,2,0]});
  assert.equal(r.records.length,3,r.out);
  assert.deepEqual(r.records.map(a=>a.first.ok),[true,false,true]);
});
