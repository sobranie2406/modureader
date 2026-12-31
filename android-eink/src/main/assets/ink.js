// Classic scripts so Android 7 devices with WebView 70+ use the same compiled reader.
(function () {
  'use strict'
  var chrome = navigator.userAgent.match(/Chrome\/(\d+)/)
  function send(event, data) {
    Ink.post(JSON.stringify({event: event, data: data}))
  }
  if (chrome && Number(chrome[1]) < 70) {
    send('error', '请将 Android 系统 WebView 更新到 70 或更高版本')
    return
  }
  var params = new URLSearchParams(location.search)
  var pdf = JSON.parse(params.get('url')).endsWith('.pdf')
  var prefs = JSON.parse(params.get('settings'))
  var style = {
    readerPlatform: 'android', mobileTouchPaging: true, mobileImageFit: true,
    inkLite: true, eInkMode: true, eInkDisableAnimations: true, pageTurnStyle: 'noAnimation',
    allowScript: false, tapOnlyPageTurn: true, continuousScroll: false,
    maxColumnCount: 1, columnThreshold: 9999, fontColor: '#000000', backgroundColor: '#ffffff',
    backgroundImage: 'none', letterSpacing: 0, textIndent: 0, paragraphSpacing: .35,
    fontWeight: 400, fontName: prefs.font ? 'InkFont' : 'system',
    fontPath: prefs.font ? '/font' : '', spacing: prefs.spacing / 10,
    fontSize: prefs.size / 16, topMargin: 12, bottomMargin: 12, sideMargin: prefs.margin,
    writingMode: prefs.vertical ? 'vertical-rl' : 'horizontal-tb',
    justify: true, hyphenate: true, textAlign: 'justify', selectionLocale: 'zh-CN'
  }
  params.set('style', JSON.stringify(style))
  params.set('readingRules', JSON.stringify({convertChineseMode:pdf ? 'none' : prefs.convertChineseMode || 'none', epubTocMode:prefs.tocMode || 'auto'}))
  history.replaceState(null, '', '?' + params)
  var results = []
  window.inkSearch = async function (query) {
    results = []
    await search(query)
    if (results) send('results', results)
  }
  function toc(items, target) {
    for (var item of items || []) {
      if (target.length >= 3000) break
      var start = target.length
      var row = ['　'.repeat(Math.min(4, (item.level || 1) - 1)) + String(item.label || '').slice(0,120), item.href]
      if (item.href != null && item.href !== '') target.push(row)
      else if (item.subitems && item.subitems.length && start < 2999) target.push(row)
      else continue
      if (item.subitems) toc(item.subitems, target)
      // A heading with no link opens its first navigable child.
      if (row[1] == null || row[1] === '') {
        if (target.length > start + 1) row[1] = target[start + 1][1]
        else target.pop()
      }
    }
    return target
  }
  async function thumbnail() {
    var blob = await reader.view.book.getCover()
    if (!blob || blob.size > 8 * 1024 * 1024) return
    var image = await createImageBitmap(blob, {resizeWidth:96, resizeHeight:136})
    var canvas = document.createElement('canvas')
    canvas.width = 96
    canvas.height = 136
    var ctx = canvas.getContext('2d')
    ctx.filter = 'grayscale(1)'
    ctx.drawImage(image, 0, 0, 96, 136)
    image.close()
    send('cover',canvas.toDataURL('image/jpeg',.8).split(',')[1])
  }
  var turning = false
  window.inkTurn = async function (forward) {
    if (turning) return
    turning = true
    try { await (forward ? nextPage() : prevPage()) }
    finally { turning = false }
  }
  window.inkSpeak = async function (id, first) {
    try {
      if (first) ttsSetParagraphMode(true, 400)
      var text = await (first ? ttsHere() : ttsNext())
      send('speech', {id:id, text:text || ''})
    } catch (_) { send('speech', {id:id, text:''}) }
  }
  window.flutter_inappwebview = {callHandler: async function (name, data) {
    switch (name) {
      case 'onPdfReadingSettings':
        if (pdf) return {mode:'pdf', view:{mode:'single', zoom:1, fit:'screen'},
          enabled:prefs.crop, layout:{version:1, pages:{}, all:{autoCrop:true}}}
        break
      case 'onSetToc': send('toc', toc(data, [])); break
      case 'onClick': send('tap', data.x); break
      case 'onLoadEnd':
        send('ready')
        if (prefs.cover) thumbnail().catch(function () {})
        break
      case 'onReaderLoadError': send('error', '打开失败，请检查文件格式或系统 WebView'); break
      case 'onRelocated': send('position', data); break
      case 'onReaderTap': return false
      case 'onSelectionEnd':
        if (!data.footnote) send('selection', {text:data.text, cfi:data.cfi})
        break
      case 'onSelectionCleared': send('clear'); break
      case 'onImageClick': {
        var img = document.createElement('img')
        img.id = 'ink-preview'
        img.style.cssText = 'position:fixed;inset:0;top:0;left:0;z-index:2000;background:white;object-fit:contain;width:100%;height:100%'
        img.src = data.image
        img.onclick = function () { img.remove() }
        document.body.appendChild(img)
        break
      }
      case 'onSearch':
        if (!results) break
        if (data.error) { results = null; send('error','搜索失败'); break }
        for (var match of data.subitems || []) {
          if (results.length >= 200) break
          var part = match.excerpt
          results.push([typeof part === 'string' ? part : [part.pre,part.match,part.post].join(''), match.cfi])
        }
        if (results.length === 200) {
          send('results', results)
          results = null
          clearSearch()
        }
        break
    }
    return null
  }}
  window.inkBack = function () {
    var img = document.getElementById('ink-preview')
    if (img) { img.remove(); return true }
    if (window.isFootNoteOpen && isFootNoteOpen()) { closeFootNote(); return true }
    return false
  }
  function load(src, done) {
    var script = document.createElement('script')
    script.src = src
    script.onerror = function () { send('error','阅读引擎加载失败') }
    script.onload = done
    document.head.appendChild(script)
  }
  function start() { load('dist/bundle.js', function () {}) }
  if (pdf) load('dist/pdf-legacy.js', function () {
    pdfjsLib.GlobalWorkerOptions.workerSrc = 'dist/pdf-legacy.worker.js'
    start()
  })
  else start()
})()
