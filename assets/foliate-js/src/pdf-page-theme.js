import { encodeDocumentCanvas } from './pdf-region-renderer.js'

// Display transforms only. The original raster, text layer and annotation DOM stay intact.
const channels = rgb => [rgb >>> 16, (rgb >>> 8) & 255, rgb & 255]
const validColor = rgb => Number.isInteger(rgb) && rgb >= 0 && rgb <= 0xffffff
const weights = [.2126, .7152, .0722]

const luma = rgb => channels(rgb).reduce((sum, c, i) => sum + c * weights[i], 0)

const readerRgb = hex => typeof hex === 'string' && /^#[a-f\d]{6}([a-f\d]{2})?$/i.test(hex)
    ? parseInt(hex.slice(1, 7), 16) : null

export function resolvePdfTheme(value, night, readerColors) {
    const preserve = value?.preserveImages === true
    if (value?.preset === 'original') return null
    if (value?.preset === 'reader') {
        const paper = readerRgb(readerColors?.paper), ink = readerRgb(readerColors?.ink)
        if (paper != null && ink != null) return { mode: 'paper', paper, ink, preserve }
    }
    if (['sepia', 'green', 'gray', 'dark', 'black', 'custom', 'modu', 'episteme'].includes(value?.preset) &&
        validColor(value.paper) && validColor(value.ink)) {
        return { mode: 'paper', paper: value.paper, ink: value.ink, preserve }
    }
    if (value?.preset !== 'reverse' && !night) return null
    const mode = ['lightness', 'luma', 'symmetric'].includes(value?.inversion) ? value.inversion : 'rgb'
    return { mode, paper: 0, ink: 0xffffff, preserve }
}

// A single filter also covers subsequently decoded zoom tiles, without a pixel readback.
function paperFilter(doc, theme, id) {
    const ns = 'http://www.w3.org/2000/svg'
    const svg = doc.createElementNS(ns, 'svg')
    svg.setAttribute('width', '0')
    svg.setAttribute('height', '0')
    svg.style.position = 'absolute'
    svg.setAttribute('aria-hidden', 'true')
    const filter = doc.createElementNS(ns, 'filter')
    filter.id = id
    filter.setAttribute('color-interpolation-filters', 'sRGB')
    const matrix = doc.createElementNS(ns, 'feColorMatrix')
    const ink = channels(theme.ink)
    const rows = channels(theme.paper).map((p, c) =>
        [...weights.map(w => w * (p - ink[c]) / 255), 0, ink[c] / 255].join(' '))
    matrix.setAttribute('values', rows.join(' ') + ' 0 0 0 1 0')
    filter.append(matrix)
    svg.append(filter)
    doc.body.append(svg)
    return svg
}

// A page-sized scan (including a mosaic of strips) is paper, not an illustration.
export function illustrationRects(analysis) {
    const images = analysis?.images ?? []
    const isPage = r => (r.right - r.left) * (r.bottom - r.top) >= .65
    if (analysis?.imageCoverage >= .65 && !images.some(isPage)) return []
    return images.filter(r => !isPage(r))
}

// Transform a bounded strip in place. Alpha is unchanged.
export function tintPdfPixels(data, theme) {
    const { mode, preserve } = theme
    const [wr, wg, wb] = mode === 'symmetric' ? [1 / 3, 1 / 3, 1 / 3] : weights
    const [pr, pg, pb] = channels(theme.paper), [ir, ig, ib] = channels(theme.ink)
    for (let i = 0; i < data.length; i += 4) {
        const r = data[i], g = data[i + 1], b = data[i + 2]
        const lo = Math.min(r, g, b), hi = Math.max(r, g, b)
        // For illustrations flattened into a scan, keep strong colour but still tone yellowed paper.
        if (preserve && hi - lo >= Math.max(32, hi / 4)) continue
        if (mode === 'paper') {
            const light = (wr * r + wg * g + wb * b) / 255
            data[i] = ir + (pr - ir) * light
            data[i + 1] = ig + (pg - ig) * light
            data[i + 2] = ib + (pb - ib) * light
        } else if (mode === 'rgb' || lo === hi) {
            data[i] = 255 - r
            data[i + 1] = 255 - g
            data[i + 2] = 255 - b
        } else if (mode === 'lightness') {
            const offset = 255 - lo - hi
            data[i] = r + offset
            data[i + 1] = g + offset
            data[i + 2] = b + offset
        } else {
            // Keep the hue and fraction of available chroma at the reflected luma.
            const y = wr * r + wg * g + wb * b, inverse = 255 - y
            const down = y - lo, up = hi - y
            const scale = Math.min(inverse / down, y / up) / Math.min(y / down, inverse / up)
            data[i] = inverse + (r - y) * scale
            data[i + 1] = inverse + (g - y) * scale
            data[i + 2] = inverse + (b - y) * scale
        }
    }
}

const pages = new WeakMap()

async function encodeTint(canvas, img, theme, rects, active) {
    const width = canvas.width = img.naturalWidth
    const height = canvas.height = img.naturalHeight
    const ctx = canvas.getContext('2d', {willReadFrequently: true})
    if (!ctx) throw new Error('PDF theme canvas unavailable')
    ctx.drawImage(img, 0, 0)
    const rows = Math.max(1, Math.floor(131072 / width))
    let started = performance.now()
    for (let y = 0; y < height; y += rows) {
        const strip = ctx.getImageData(0, y, width, Math.min(height - y, rows))
        tintPdfPixels(strip.data, theme)
        ctx.putImageData(strip, 0, y)
        if (y + rows < height && performance.now() - started > 6) {
            await new Promise(resolve => setTimeout(resolve, 0))
            if (!active()) return
            started = performance.now()
        }
    }
    const region = img.pdfRegion ?? {x: 0, y: 0, width: 1, height: 1}
    for (const rect of rects) {
        const x = (rect.left - region.x) * width / region.width
        const y = (rect.top - region.y) * height / region.height
        const w = (rect.right - rect.left) * width / region.width
        const h = (rect.bottom - rect.top) * height / region.height
        if (w > 0 && h > 0 && x < width && y < height && x + w > 0 && y + h > 0)
            ctx.drawImage(img, x, y, w, h, x, y, w, h)
    }
    return encodeDocumentCanvas(canvas)
}

async function paint(state, img, slot, layer) {
    const active = () => img.isConnected && state.layers.get(slot) === layer && img.ownerDocument.defaultView
    const rects = await state.illustrations
    if (!active()) return
    // Frames with scripting disabled display canvas fallback content. Use a decoded
    // image like the base page without changing the book's sandbox permissions.
    const canvas = img.ownerDocument.createElement('canvas')
    let blob
    try {
        blob = await encodeTint(canvas, img, state.theme, rects, active)
    } finally {
        canvas.width = canvas.height = 0
    }
    if (!active() || !blob) return
    const url = URL.createObjectURL(blob)
    try {
        layer.src = url
        await layer.decode()
    } finally {
        URL.revokeObjectURL(url)
    }
    if (!active()) return
    const style = img.style
    Object.assign(layer.style, {position: 'absolute', pointerEvents: 'none',
        zIndex: style.zIndex || '0', left: style.left || '0', top: style.top || '0',
        width: style.width || img.width + 'px', height: style.height || img.height + 'px'})
    layer.alt = ''
    layer.dataset.pdfTint = slot
    layer.setAttribute('aria-hidden', 'true')
    img.ownerDocument.body.append(layer)
}

// Called after decode for both base pages and cropped, high-resolution details.
export function bindPdfBitmap(img, region) {
    img.pdfRegion = region
    const state = pages.get(img.ownerDocument)
    if (!state?.layers || !img.naturalWidth || !img.naturalHeight) return
    const slot = img.hasAttribute('data-document-detail') ? 'detail' : 'base'
    state.layers.get(slot)?.remove()
    const layer = img.ownerDocument.createElement('img')
    state.layers.set(slot, layer)
    paint(state, img, slot, layer).catch(() => {
        // Retain the immediate CSS rendering if a WebView refuses bitmap access.
        if (state.layers.get(slot) === layer) state.layers.delete(slot)
    })
}

export function applyPdfTheme(doc, theme, analyze, platform) {
    // macOS WKWebView can drop the entire PDF bitmap when an SVG filter is applied.
    const bitmapPaper = theme?.mode === 'paper' && platform === 'macos'
    const key = JSON.stringify([theme, bitmapPaper])
    const previous = pages.get(doc)
    if (previous?.key === key) return
    if (previous) {
        previous.sheet.remove()
        previous.svg?.remove()
        previous.layers?.forEach(layer => layer.remove())
        previous.layers?.clear()
        pages.delete(doc)
    }
    if (!theme) return
    const sheet = doc.createElement('style')
    sheet.id = 'modu-pdf-night-mode'
    const state = { key, sheet, theme }
    pages.set(doc, state)
    // WebKit reuses the previous color matrix if a replacement filter has the same URL.
    const id = 'modu-pdf-paper-' + theme.paper + '-' + theme.ink
    if (theme.mode === 'paper' && !bitmapPaper) state.svg = paperFilter(doc, theme, id)
    // Keep text readable while the exact colors are painted, even if canvas decoding fails.
    const filter = state.svg ? 'url(#' + id + ')' :
        bitmapPaper && luma(theme.paper) >= luma(theme.ink) ? 'none' : 'invert(1)'
    sheet.textContent = 'html, body { background: rgb(' + channels(theme.paper).join(',') + ') !important; }' +
        'img[data-document-base], img[data-document-detail] { filter: ' + filter + '; }' +
        '[data-manga-layer] { filter: ' + filter + ' !important; }'
    doc.head.append(sheet)
    if (!theme.preserve && (state.svg || theme.mode === 'rgb')) return
    state.layers = new Map()
    state.illustrations = theme.preserve
        ? Promise.resolve().then(analyze).then(illustrationRects).catch(() => [])
        : []
    for (const img of doc.querySelectorAll('img[data-document-base], img[data-document-detail]'))
        bindPdfBitmap(img, img.pdfRegion)
}
