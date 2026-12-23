import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'

const script = readFileSync(new URL('../android-eink/src/main/assets/ink.js', import.meta.url), 'utf8')

function reader(ext, version = 70) {
  const events = [], scripts = []
  const ctx = {
    navigator: { userAgent: 'Chrome/' + version },
    location: { search: new URLSearchParams({
      url: JSON.stringify('/book/test.' + ext),
      settings: JSON.stringify({ size: 20, spacing: 16, margin: 6, crop: true }),
    }).toString() },
    history: { replaceState(_, __, url) { ctx.style = JSON.parse(new URLSearchParams(url).get('style')) } },
    URLSearchParams,
    document: { createElement: () => ({}), head: { appendChild: el => scripts.push(el) } },
    Ink: { post: value => events.push(JSON.parse(value)) },
  }
  ctx.window = ctx
  vm.runInNewContext(script, ctx)
  return { ctx, events, scripts }
}

test('Ink starts EPUB without the PDF engine, scripts or page animation', async () => {
  const { ctx, events, scripts } = reader('epub')
  assert.deepEqual(scripts.map(s => s.src), ['dist/bundle.js'])
  assert.equal(ctx.style.inkLite, true)
  assert.equal(ctx.style.eInkMode, true)
  assert.equal(ctx.style.pageTurnStyle, 'noAnimation')
  assert.equal(ctx.style.allowScript, false)
  assert.equal(ctx.style.tapOnlyPageTurn, true)
  assert.equal(ctx.style.continuousScroll, false)
  for (const x of [.1, .5, .9]) await ctx.flutter_inappwebview.callHandler('onClick', { x })
  assert.deepEqual(events.map(e => e.data), [.1, .5, .9])
  const turns = []
  ctx.nextPage = () => turns.push(1)
  ctx.prevPage = () => turns.push(-1)
  await Promise.all([ctx.inkTurn(true), ctx.inkTurn(true)])
  await ctx.inkTurn(false)
  assert.deepEqual(turns, [1, -1])
})

test('Ink loads PDF worker before the reader and requests one screen-sized page', async () => {
  const { ctx, scripts } = reader('pdf')
  assert.equal(scripts[0].src, 'dist/pdf-legacy.js')
  ctx.pdfjsLib = { GlobalWorkerOptions: {} }
  scripts[0].onload()
  assert.equal(ctx.pdfjsLib.GlobalWorkerOptions.workerSrc, 'dist/pdf-legacy.worker.js')
  assert.equal(scripts[1].src, 'dist/bundle.js')
  const config = await ctx.flutter_inappwebview.callHandler('onPdfReadingSettings')
  assert.equal(config.view.mode, 'single')
  assert.equal(config.view.fit, 'screen')
  assert.equal(config.enabled, true)
})

test('Ink reports missing WebView support and preserves system speech session IDs', async () => {
  const old = reader('epub', 69)
  assert.equal(old.events[0].event, 'error')
  assert.equal(old.scripts.length, 0)
  const { ctx, events } = reader('epub')
  ctx.ttsSetParagraphMode = () => {}
  ctx.ttsHere = () => '第一段'
  ctx.ttsNext = () => '第二段'
  await ctx.inkSpeak(7, true)
  await ctx.inkSpeak(7, false)
  assert.deepEqual(events.map(e => e.data), [{id:7, text:'第一段'}, {id:7, text:'第二段'}])
})
