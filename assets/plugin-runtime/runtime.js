/* Trusted host bootstrap. Plugin source is passed as data, never HTML. */
(() => {
  'use strict';
  let worker = null, workerUrl = null, count = 0, started = false, closed = false, ready = null, retry = null;
  const clearReadiness = () => {
    if (ready) window.removeEventListener('flutterInAppWebViewPlatformReady', ready);
    if (retry !== null) clearTimeout(retry);
    ready = null; retry = null;
  };
  const stop = () => { closed=true; clearReadiness(); if (worker) worker.terminate(); worker = null; if(workerUrl) URL.revokeObjectURL(workerUrl); workerUrl=null; };
  window.moduPluginStop = stop;
  window.moduPluginStart = ({source, input, handler, maxMessageBytes = 65536, captureDiagnostics = false}) => {
    if (closed) return 'stopped';
    if (started) return 'running';
    const bridge = window.flutter_inappwebview;
    if (!bridge || typeof bridge.callHandler !== 'function') {
      if (!ready) {
        ready=()=>window.moduPluginStart({source,input,handler,maxMessageBytes,captureDiagnostics});
        window.addEventListener('flutterInAppWebViewPlatformReady',ready,{once:true});
      }
      // Native startup can emit its ready event before callHandler is injected.
      // The host deadline owns this retry and calls stop on timeout/cancellation.
      if (retry === null) retry=setTimeout(()=>{retry=null;window.moduPluginStart({source,input,handler,maxMessageBytes,captureDiagnostics});},50);
      return 'waiting_bridge';
    }
    clearReadiness();
    started = true;
    const messageLimit = maxMessageBytes === 4194304 ? 4194304 : 65536;
    const fitsMessage = text => {
      if (typeof text !== 'string' || text.length > messageLimit) return false;
      let bytes = 0;
      for (let i = 0; i < text.length; i++) {
        const code = text.charCodeAt(i);
        if (code < 128) bytes++;
        else if (code < 2048) bytes += 2;
        else if (code >= 0xd800 && code <= 0xdbff &&
            i + 1 < text.length && text.charCodeAt(i + 1) >= 0xdc00 &&
            text.charCodeAt(i + 1) <= 0xdfff) { bytes += 4; i++; }
        else bytes += 3;
        if (bytes > messageLimit) return false;
      }
      return true;
    };
    const send = value => bridge.callHandler(handler, JSON.stringify(value));
    if (typeof Worker !== 'function' || typeof Blob !== 'function') {
      void send({kind:'error'}); return 'unsupported_worker';
    }
    const prelude = `
      'use strict';
      const pending = new Map(); let next = 0, calls = 0, dialogs = 0;
      const post = self.postMessage.bind(self);
      const deny = () => { throw new Error('Use the host API'); };
      for (const key of ['fetch','XMLHttpRequest','WebSocket','EventSource','importScripts','Worker','SharedWorker','indexedDB','caches']) {
        Object.defineProperty(self,key,{value:deny,writable:false,configurable:false});
      }
      const captureDiagnostics = ${captureDiagnostics === true};
      const logLine = 2000, logCap = 100; let logCount = 0;
      const text = value => {
        try {
          const rendered = typeof value === 'string' ? value
            : (() => { try { return JSON.stringify(value); } catch (_) { return String(value); } })();
          return typeof rendered === 'string' ? rendered.slice(0, logLine) : String(rendered).slice(0, logLine);
        } catch (_) { return '[unreadable]'; }
      };
      const log = level => (...values) => {
        if (logCount >= logCap) return;
        logCount++;
        post({kind:'log',level,text:values.slice(0,16).map(text).join(' ').slice(0,logLine)});
      };
      if (captureDiagnostics) Object.defineProperty(self,'console',{value:Object.freeze({
        log:log('log'),info:log('info'),warn:log('warn'),error:log('error'),debug:log('debug')
      }),writable:false,configurable:false});
      const request = (method,argumentsValue={}) => new Promise((resolve,reject) => {
        // Dart additionally checks the reader context and all capabilities.
        const dialog = ['ui.select','ui.confirm','ui.prompt'].includes(method);
        if (pending.size || (dialog ? ++dialogs > 23 : ++calls > 16)) { reject(new Error('Plugin request limit')); return; }
        next++;
        pending.set(next,{resolve,reject}); post({kind:'call',id:next,method,arguments:argumentsValue});
      });
      const modu = Object.freeze({
        http:Object.freeze({get:args=>request('http.get',args),request:args=>request('http.request',args)}),
        library:Object.freeze({
          list:args=>request('library.list',args),
          tags:args=>request('library.tags',args),
          groups:args=>request('library.groups',args),
          tag:args=>request('library.tag',args),
          move:args=>request('library.move',args)
        }),
        books:Object.freeze({
          content:args=>request('books.content',args),
          chapter:args=>request('books.chapter',args),
          segments:args=>request('books.segments',args),
          toc:args=>request('books.toc',args)
        }),
        notes:Object.freeze({
          list:args=>request('notes.list',args),
          save:args=>request('notes.save',args)
        }),
        reading:Object.freeze({
          stats:args=>request('reading.stats',args),
          history:args=>request('reading.history',args),
          position:args=>request('reading.position',args),
          applyPosition:args=>request('reading.applyPosition',args),
          locate:args=>request('reading.locate',args)
        }),
        reader:Object.freeze({
          publishMarks:args=>request('reader.publishMarks',args)
        }),
        search:Object.freeze({library:args=>request('search.library',args)}),
        knowledge:Object.freeze({search:args=>request('knowledge.search',args)}),
        dictionary:Object.freeze({lookup:args=>request('dictionary.lookup',args)}),
        ai:Object.freeze({complete:args=>request('ai.complete',args)}),
        translate:Object.freeze({text:args=>request('translate.text',args)}),
        tts:Object.freeze({speak:args=>request('tts.speak',args)}),
        clipboard:Object.freeze({
          read:()=>request('clipboard.read'),
          write:args=>request('clipboard.write',args)
        }),
        share:Object.freeze({text:args=>request('share.text',args)}),
        ui:Object.freeze({
          confirm:args=>request('ui.confirm',args),
          prompt:args=>request('ui.prompt',args),
          select:args=>request('ui.select',args),
          progress:args=>request('ui.progress',args)
        }),
        open:Object.freeze({url:args=>request('open.url',args)}),
        storage:Object.freeze({
          list:()=>request('storage.list'),
          read:args=>request('storage.read',args),
          write:args=>request('storage.write',args),
          remove:args=>request('storage.remove',args)
        }),
        permissions:Object.freeze({
          request:args=>request('permissions.request',args),
          status:()=>request('permissions.status')
        }),
        articles:Object.freeze({capture:()=>request('articles.capture')}),
        privateLibrary:Object.freeze({
          open:()=>request('privateLibrary.open'),lock:()=>request('privateLibrary.lock'),
          state:()=>request('privateLibrary.state'),
          updateOptions:args=>request('privateLibrary.updateOptions',args),
          selectBooks:args=>request('privateLibrary.selectBooks',args),
          setPrivate:args=>request('privateLibrary.setPrivate',args)
        })
      });
      self.onmessage = async event => {
        const message = event.data;
        if (message.reply) {
          const task=pending.get(message.reply); if(!task)return;
          pending.delete(message.reply);
          if(message.error){
            // Keep the host's failure code: a permission the user has not
            // granted must not look like a broken package.
            const error=new Error('Plugin request failed');
            error.moduCode=typeof message.code==='string'?message.code:'execution';
            task.reject(error);
          }else task.resolve(message.value);
          return;
        }
        if (!message.start) return;
        try {
          if (typeof window !== 'undefined' || typeof document !== 'undefined' || typeof flutter_inappwebview !== 'undefined') throw new Error('Unsupported runtime');
          const result = await (async (input, modu) => {
    `;
    const suffix = `
          })(message.input,modu);
          post({kind:'result',value:result});
        } catch (error) {
          // Report the code the host gave us, or 'execution' for a script bug,
          // so the diagnostics panel names the real cause. The name and message
          // travel too: without them a failing plugin action is an unreadable
          // 'execution' and its author has to guess.
          post({kind:'error',
            code:(error&&typeof error.moduCode==='string')?error.moduCode:'execution',
            ...(captureDiagnostics ? {detail:(text((error&&error.name)||'Error')+': '+text((error&&error.message)||'')).slice(0,400)} : {})});
        }
      };
    `;
    // Forwarded console lines are capped separately from protocol messages, and
    // with its own counter: `logCount` belongs to the worker scope and is not
    // visible here.
    const logForwardCap = 100;
    let forwardedLogs = 0;
    const url = URL.createObjectURL(new Blob([prelude, source, suffix],{type:'application/javascript'}));
    workerUrl = url;
    try { worker = new Worker(url); } catch (_) { void send({kind:'error'}); return 'worker_error'; }
    const current = worker;
    current.onerror = () => { if(worker===current){stop();void send({kind:'error'});} };
    current.onmessage = async event => {
      if (worker !== current) return;
      let json;
      try { json = JSON.stringify(event.data); } catch (_) { stop();void send({kind:'error'});return; }
      const message = event.data;
      // Console lines are diagnostics, not protocol traffic: they must not
      // consume the 40-message budget a real call sequence needs, and they are
      // dropped (not fatal) once their own cap is reached.
      if (message && message.kind === 'log') {
        if (captureDiagnostics !== true || ++forwardedLogs > logForwardCap || !fitsMessage(json)) return;
        void Promise.resolve(bridge.callHandler(handler, json)).catch(() => {});
        return;
      }
      if (!message || typeof message !== 'object' || ++count > 40 || !fitsMessage(json)) {
        stop();void send({kind:'error'});return;
      }
      if (message.kind === 'call') {
        try {
          const response = await bridge.callHandler(handler,json);
          if(worker===current)current.postMessage({reply:message.id,...response});
        } catch (_) { if(worker===current)current.postMessage({reply:message.id,error:true}); }
      } else {
        stop();void bridge.callHandler(handler,json);
      }
    };
    current.postMessage({start:true,input});
    return 'running';
  };
})();
