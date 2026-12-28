import test from 'node:test'
import assert from 'node:assert/strict'
import { pdfThemeSource } from './fixtures/pdf-theme-source.mjs'
import { createRequire } from 'node:module'
const { JSDOM } = createRequire(`${process.env.MODU_JSDOM_ROOT || '/private/tmp/modu-119-js-tests'}/package.json`)('jsdom')
const { resolvePdfTheme, applyPdfTheme, tintPdfPixels, bindPdfBitmap, illustrationRects } =
    await import(pdfThemeSource)
const invert = (inversion, preserveImages = false) =>
    resolvePdfTheme({preset: 'reverse', inversion, preserveImages}, false)
const pixel = (theme, r, g, b) => {
    const data = new Uint8ClampedArray([r, g, b, 201])
    tintPdfPixels(data, theme)
    assert.equal(data[3], 201)
    return [...data.subarray(0, 3)]
}

test('legacy views follow night mode, explicit book preferences win, invalid colors stay out of CSS', () => {
    assert.equal(resolvePdfTheme(null, false), null)
    assert.equal(resolvePdfTheme(undefined, true).mode, 'rgb')
    assert.equal(resolvePdfTheme({preset: 'original'}, true), null)
    assert.equal(resolvePdfTheme({preset: 'auto', inversion: 'symmetric'}, true).mode, 'symmetric')
    assert.equal(resolvePdfTheme({preset: 'custom', paper: 'red', ink: 0}, false), null)
    assert.equal(resolvePdfTheme({preset: 'custom', paper: 0, ink: 0x1000000}, false), null)
    assert.equal(invert('unknown').mode, 'rgb')
})

test('reader paper and ink follow the current read theme while copied palettes stay fixed', () => {
    const colors = {paper: '#ABCDEFff', ink: '#101010'}
    const reader = {preset: 'reader', preserveImages: true}
    assert.deepEqual(resolvePdfTheme(reader, true, colors),
        {mode: 'paper', paper: 0xabcdef, ink: 0x101010, preserve: true})
    assert.equal(resolvePdfTheme(reader, false, {...colors, ink: '#abc;'}), null)
    assert.equal(resolvePdfTheme(reader, true).mode, 'rgb')
    for (const preset of ['modu', 'episteme']) {
        const theme = {preset, paper: 0xf6ecd8, ink: 0x2f2118}
        assert.deepEqual(resolvePdfTheme(theme, true, colors),
            {mode: 'paper', paper: theme.paper, ink: theme.ink, preserve: false})
    }
})

test('all four modes invert every neutral tone exactly and distinguish colored ink', () => {
    for (const name of ['rgb', 'lightness', 'luma', 'symmetric']) {
        const mode = invert(name)
        for (let i = 0; i <= 255; i++)
            assert.deepEqual(pixel(mode, i, i, i), Array(3).fill(255 - i))
    }
    assert.deepEqual(pixel(invert('rgb'), 255, 0, 0), [0, 255, 255])
    assert.deepEqual(pixel(invert('lightness'), 241, 100, 30), [225, 84, 14])
    assert.deepEqual(pixel(invert('luma'), 255, 0, 0), [255, 186, 186])
    assert.deepEqual(pixel(invert('symmetric'), 255, 0, 0), [255, 128, 128])
    for (const [name, weights] of [['luma', [.2126, .7152, .0722]], ['symmetric', [1 / 3, 1 / 3, 1 / 3]]]) {
        for (const source of [[230, 160, 75], [0, 240, 8], [70, 0, 255], [255, 254, 255], [0, 0, 1]]) {
            const out = pixel(invert(name), ...source)
            const total = weights.reduce((sum, w, i) => sum + w * (source[i] + out[i]), 0)
            assert.ok(Math.abs(total - 255) <= 0.51)
            // Byte quantization can merge adjacent colors near black or white.
            assert.equal(out[source.indexOf(Math.max(...source))], Math.max(...out))
        }
    }
})

test('palette endpoints map black to ink and white to paper; whole scans remain readable', () => {
    const theme = resolvePdfTheme({preset: 'custom', paper: 0xfff1d4, ink: 0x432f1c, preserveImages: true}, true)
    assert.deepEqual(pixel(theme, 0, 0, 0), [67, 47, 28])
    assert.deepEqual(pixel(theme, 255, 255, 255), [255, 241, 212])
    assert.deepEqual(pixel(theme, 255, 0, 10), [255, 0, 10])
    assert.deepEqual(pixel(theme, 41, 100, 79), [41, 100, 79])
    assert.deepEqual(pixel(invert('rgb', true), 244, 226, 205), [11, 29, 50])
    const page = {left: 0, right: 1, top: 0, bottom: 1}
    const figure = {left: .5, right: .8, top: .3, bottom: .45}
    assert.deepEqual(illustrationRects({images: [page, figure], imageCoverage: 1}), [figure])
    assert.deepEqual(illustrationRects({images: [{...page, right: .5}, {...page, left: .5}], imageCoverage: 1}), [])
})

test('protected rectangles follow cropped zoom tiles; late analysis cannot restore an old theme', async () => {
    const dom = new JSDOM('<img data-document-base><div class="textLayer">Text</div>')
    const doc = dom.window.document
    const calls = []
    dom.window.HTMLCanvasElement.prototype.getContext = () => ({
        drawImage: (...args) => calls.push(args.slice(1)),
        getImageData: () => ({data: new Uint8ClampedArray([255, 255, 255, 255])}),
        putImageData: strip => assert.equal(strip.data[0], 0),
    })
    dom.window.HTMLCanvasElement.prototype.toBlob = callback => callback(new Blob(['png']))
    dom.window.HTMLImageElement.prototype.decode = async () => {}
    const detail = doc.createElement('img')
    detail.dataset.documentDetail = ''
    Object.defineProperties(detail, {naturalWidth: {value: 200}, naturalHeight: {value: 100}})
    doc.body.append(detail)
    const figure = {left: .625, right: .75, top: .25, bottom: .5}
    const region = {x: .5, y: .25, width: .5, height: .5}
    detail.pdfRegion = region
    const flush = () => new Promise(resolve => setTimeout(resolve, 0))
    let finish
    const pending = new Promise(resolve => { finish = resolve })
    applyPdfTheme(doc, invert('luma', true), () => pending)
    applyPdfTheme(doc, null)
    finish({images: [figure]})
    await flush()
    assert.equal(calls.length, 0)
    applyPdfTheme(doc, invert('rgb', true), async () => ({images: [figure]}))
    await flush()
    assert.deepEqual(calls.at(-1), [50, 0, 50, 50, 50, 0, 50, 50])
    assert.equal(doc.querySelector('canvas'), null)
    assert.equal(doc.querySelector('img[data-pdf-tint="detail"]').style.pointerEvents, 'none')
    bindPdfBitmap(detail, {...region, x: 0})
    await flush()
    assert.equal(doc.querySelectorAll('img[data-pdf-tint]').length, 1)
    assert.deepEqual(calls.at(-1), [0, 0])
    applyPdfTheme(doc, null)
    assert.equal(doc.querySelector('img[data-pdf-tint]'), null)
    let decode
    dom.window.HTMLImageElement.prototype.decode = () => new Promise(resolve => {decode = resolve})
    applyPdfTheme(doc, invert('lightness'))
    await flush()
    applyPdfTheme(doc, null)
    decode()
    await flush()
    assert.equal(doc.querySelector('img[data-pdf-tint]'), null)
    dom.window.close()
})

test('macOS tints the base and zoom bitmaps without SVG or enabling illustration protection', async () => {
    const dom = new JSDOM('<img data-document-base><img data-document-detail>')
    const doc = dom.window.document
    const images = [...doc.images]
    for (const img of images)
        Object.defineProperties(img, {naturalWidth: {value: 3}, naturalHeight: {value: 1}})
    const painted = []
    dom.window.HTMLCanvasElement.prototype.getContext = () => ({
        drawImage() {},
        getImageData: () => ({data: new Uint8ClampedArray([
            0, 0, 0, 255, 255, 255, 255, 255, 255, 0, 0, 255,
        ])}),
        putImageData: strip => painted.push([...strip.data]),
    })
    dom.window.HTMLCanvasElement.prototype.toBlob = cb => cb(new Blob(['png']))
    dom.window.HTMLImageElement.prototype.decode = async () => {}
    const flush = () => new Promise(resolve => setTimeout(resolve, 0))
    const light = resolvePdfTheme({preset: 'green', paper: 0xdcebd7, ink: 0x213b2a}, false)
    let analyzed = 0
    const analyze = () => { analyzed++; return {} }
    try {
        for (const platform of ['android', 'ios', 'windows', 'linux', 'ohos']) {
            applyPdfTheme(doc, light, analyze, platform)
            assert.ok(doc.querySelector('feColorMatrix'))
            applyPdfTheme(doc, null)
        }
        applyPdfTheme(doc, light, analyze, 'macos')
        await flush()
        assert.equal(doc.querySelector('feColorMatrix'), null)
        assert.equal(analyzed, 0)
        assert.equal(doc.querySelectorAll('[data-pdf-tint]').length, 2)
        assert.equal(painted.length, 2)
        for (const pixels of painted) {
            assert.deepEqual(pixels.slice(0, 8), [33, 59, 42, 255, 220, 235, 215, 255])
            assert.notDeepEqual(pixels.slice(8), [255, 0, 0, 255])
        }
        applyPdfTheme(doc, {...light, preserve: true}, analyze, 'macos')
        await flush()
        assert.equal(analyzed, 1)
        assert.deepEqual(painted.at(-1).slice(8), [255, 0, 0, 255])
        dom.window.HTMLCanvasElement.prototype.getContext = () => null
        applyPdfTheme(doc, {...light, paper: 0, ink: 0xffffff}, analyze, 'macos')
        await flush()
        assert.equal(doc.querySelector('[data-pdf-tint]'), null)
        assert.equal(dom.window.getComputedStyle(images[0]).filter, 'invert(1)')
        applyPdfTheme(doc, null)
        assert.equal(dom.window.getComputedStyle(images[0]).filter, '')
    } finally { dom.window.close() }
})
