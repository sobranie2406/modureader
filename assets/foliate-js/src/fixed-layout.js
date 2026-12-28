import { applyPdfTheme, bindPdfBitmap, resolvePdfTheme } from './pdf-page-theme.js'
import { bookFrameSandbox } from './frame-script-policy.js'
import { adjacentPanel, readingRegions, restoredPanel, layoutSignature,
    validateReadingLayout, resolveReadingRegions } from './pdf-reading-layout.js'
import { normalizePdfView, pdfViewport, panPdfViewport } from './pdf-reading-viewport.js'
import { normalizeDocumentDisplay, attachDocumentGestures, reverseSinglePage } from './document-reading-options.js'
import { PdfScrollReader } from './pdf-scroll-reader.js'
import { PdfRenderBudget } from './pdf-render-budget.js'
import { attachPdfZoomInput } from './pdf-zoom-input.js'
import { FULL_PAGE } from './document-regions.js'

const PDF_SPREAD_GAP = 8
const PDF_SPREAD_SIGNATURE = 'pdf-spread'

const parseViewport = str => str
    ?.split(/[,;\s]/) // NOTE: technically, only the comma is valid
    ?.filter(x => x)
    ?.map(x => x.split('=').map(x => x.trim()))

const getViewport = (doc, viewport) => {
    // use `viewBox` for SVG
    if (doc.documentElement.localName === 'svg') {
        const [, , width, height] = doc.documentElement
            .getAttribute('viewBox')?.split(/\s/) ?? []
        return { width, height }
    }

    // get `viewport` `meta` element
    const meta = parseViewport(doc.querySelector('meta[name="viewport"]')
        ?.getAttribute('content'))
    if (meta) return Object.fromEntries(meta)

    // fallback to book's viewport
    if (typeof viewport === 'string') return parseViewport(viewport)
    if (viewport) return viewport

    // if no viewport (possibly with image directly in spine), get image size
    const img = doc.querySelector('img')
    if (img) return { width: img.naturalWidth, height: img.naturalHeight }

    // just show *something*, i guess...
    console.warn(new Error('Missing viewport properties'))
    return { width: 1000, height: 2000 }
}

// A missed WebView callback must leave the current page available for retry.
const waitForPdf = async (task, ms = 15000) => {
    let timer
    try {
        return await Promise.race([task, new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error('PDF page timed out')), ms)
        })])
    } finally { clearTimeout(timer) }
}

export class FixedLayout extends HTMLElement {
    #root = this.attachShadow({ mode: 'closed' })
    #observer = new ResizeObserver(() => { this.#render(); this.#schedulePdfDetail() })
    #spreads
    #index = -1
    defaultViewport
    spread
    #portrait = false
    #left
    #right
    #center
    #side
    #pdfLayout
    #pdfEnabled = false
    #pdfPage = -1
    #pdfPanel = 0
    #pdfTurnDirection = 1
    #pdfFallback = false
    #pdfResume
    #pdfGeneration = 0
    #pdfCompanion
    #pdfBusy = false
    #pdfQueuedTurn = null
    #pdfSwipeEnd
    #pdfRetry
    #pdfView = normalizePdfView()
    #pdfModeChanging = false
    #pdfPageViews = {}
    #pdfBoxZoom = false
    #pdfViewportDirty = false
    setPdfPageViews(value) { this.#pdfPageViews = value && typeof value === 'object' ? value : {} }
    setPdfBoxZoom(value) { this.#pdfBoxZoom = value === true; return true }
    zoomPdfView(zoom, reset = false) {
        if (!Number.isFinite(zoom) || !this.#pdfEnabled || this.#pdfBusy) return false
        this.#pdfView = { ...this.#pdfView, zoom: Math.max(1, Math.min(8, zoom)) }
        if (reset) for (const frame of this.#pdfFrames()) frame.center = null
        this.#render()
        if (reset && this.#pdfScroll) this.#pdfScroll.resetPosition()
        this.#schedulePdfDetail(true)
        return true
    }
    #pdfDetailGeneration = 0
    #pdfDetailTimer
    #pdfPrefetchTimer
    #pdfPrefetchGeneration = 0
    #pdfPrefetchTask
    #pdfDetailRender
    #pdfPendingRaster
    #pdfBudget = new PdfRenderBudget()
    #pdfScroll
    #destroyed = false
    #autoTimer
    #autoAt = 0
    #overlayers = new Map()
    #pdfNightMode = false
    readerActive = true
    #pdfReaderColors
    setPdfNightMode(enabled, paper, ink) {
        this.#pdfReaderColors = { paper, ink }
        this.#pdfNightMode = enabled === true
        this.#refreshPdfTheme()
    }
    #refreshPdfTheme() {
        if (!this.book?.sections.some(section => section.loadFrame)) return
        const theme = resolvePdfTheme(this.#pdfView.theme, this.#pdfNightMode, this.#pdfReaderColors)
        this.style.backgroundColor = theme ? '#' + theme.paper.toString(16).padStart(6, '0') : ''
        for (const { doc, index } of this.getContents()) this.#applyPdfTheme(doc, index)
    }
    #applyPdfTheme(doc, index) {
        if (!this.book?.sections[index]?.loadFrame) return
        // Comic mode keeps the surrounding paper color but clears any previous bitmap filters.
        const theme = this.#pdfView.theme
        const pageTheme = theme?.comicMode === true ? null :
            resolvePdfTheme(theme, this.#pdfNightMode, this.#pdfReaderColors)
        applyPdfTheme(doc, pageTheme, () => this.book.documentAnalysis?.page(index),
            this.getAttribute('reader-platform'))
    }
    get pdfReading() { return this.#pdfEnabled }
    get pdfWheelPans() {
        return this.#pdfEnabled && (this.#pdfView.fit === 'width' ||
            this.#pdfView.zoom > 1 || this.#pdfView.mode === 'scroll')
    }
    get isNavigating() { return this.#pdfBusy }
    get pdfView() { return { ...this.#pdfView } }
    setPdfView(value) {
        if (this.#destroyed || this.#pdfBusy || this.#pdfModeChanging || !this.book?.readingRegionRenderer) return false
        const next = normalizePdfView(value)
        const { theme, ...layout } = next
        const { theme: oldTheme, ...oldLayout } = this.#pdfView
        const changeTheme = JSON.stringify(theme) !== JSON.stringify(oldTheme)
        if (changeTheme && JSON.stringify(layout) === JSON.stringify(oldLayout)) {
            // Repaint even while zoomed or panned without touching the scroll position or PDF renderer.
            this.#pdfView = next
            this.#refreshPdfTheme()
            return true
        }
        this.#pdfScroll?.flushPosition()
        if (this.#pdfViewportDirty && this.pdfRegionLocation) this.#reportLocation('viewport')
        const previous = this.#pdfView, location = this.pdfRegionLocation
        const changeMode = next.mode !== previous.mode
        const changeImage = JSON.stringify(next.enhancement ?? {}) !== JSON.stringify(previous.enhancement ?? {}) ||
            next.display?.hideWatermarks !== previous.display?.hideWatermarks
        const center = next.fit === previous.fit ? location?.center : null
        if (next.fit !== previous.fit) for (const frame of this.#pdfFrames()) frame.center = null
        this.#pdfView = next
        if (changeTheme) this.#refreshPdfTheme()
        this.#autoAt = Date.now()
        if ((changeMode || changeImage) && this.#pdfEnabled && location) {
            this.#pdfModeChanging = changeMode
            const request = this.#showPdfPanel(location.page, location.panel, 'layout', null, center)
            const generation = this.#pdfGeneration
            return request.then(ok => {
                if (!ok && generation === this.#pdfGeneration) {
                    this.#pdfView = previous
                    if (changeTheme) this.#refreshPdfTheme()
                    this.#pdfScroll?.activate('layout')
                    this.#pdfRetry = null
                }
                return ok
            }).finally(() => { if (changeMode) this.#pdfModeChanging = false })
        }
        this.#render()
        this.#schedulePdfDetail(true)
        return true
    }
    panPdfView(dx, dy) {
        if (this.#pdfScroll && this.#pdfEnabled && !this.#pdfBusy) return this.#pdfScroll.pan(dx, dy)
        const frame = this.#center
        if (!this.#pdfEnabled || !frame?.plan || this.#pdfBusy || this.#destroyed) return false
        frame.center = panPdfViewport(frame.plan, dx, dy)
        this.#render()
        this.#schedulePdfDetail(true)
        return true
    }
    panPdfArrow(key) {
        const vector = {arrowleft: [-60, 0], arrowright: [60, 0], arrowup: [0, -60], arrowdown: [0, 60]}[key]
        if (!vector || !this.readerActive || !this.#pdfEnabled || !(this.pdfRegionLocation?.zoom > 1)) return false
        // Consume at crop edges and while loading; arrows must never fall through to paging.
        if (!this.#pdfBusy) {
            if (this.#pdfScroll) this.#pdfScroll.panWithinPage(...vector)
            else this.panPdfView(...vector)
        }
        return true
    }
    get pdfRegionLocation() {
        if (this.#pdfEnabled && this.#pdfScroll) return this.#pdfScroll.location
        if (!this.#pdfEnabled || this.#pdfPage < 0) return null
        const spread = this.#pdfView.mode === 'spread'
        return { page: this.#pdfPage, panel: this.#pdfPanel,
            total: spread || this.#pdfFallback ? 1 : readingRegions(this.#pdfLayout, this.#pdfPage).length,
            signature: spread ? PDF_SPREAD_SIGNATURE
                : this.#pdfFallback ? 'original-target' : this.#pdfLayoutSignature(this.#pdfPage),
            zoom: this.#pdfView.zoom,
            center: this.#center?.center ? { ...this.#center.center } : null }
    }
    async setPdfLayout(config, enabled, resume) {
        if (!this.book.readingRegionRenderer || this.#pdfModeChanging) return false
        const layout = validateReadingLayout(config)
        this.#pdfScroll?.flushPosition()
        if (this.#pdfViewportDirty && this.pdfRegionLocation && !this.#pdfBusy) this.#reportLocation('viewport')
        const page = this.index
        const previous = { layout: this.#pdfLayout, enabled: this.#pdfEnabled, resume: this.#pdfResume }
        this.#pdfGeneration++
        this.#cancelPdfDetail()
        this.book.readingRegionRenderer.cancel()
        this.#pdfLayout = layout
        this.#pdfResume = resume
        this.#pdfEnabled = enabled === true
        this.#pdfScroll?.suspend()
        if (page < 0) return true
        if (this.#pdfEnabled) {
            const center = resume?.page === page && resume?.signature === this.#pdfLayoutSignature(page)
                ? resume.center : null
            const request = this.#showPdfPanel(page, restoredPanel(layout, page, resume), 'layout', null, center)
            const generation = this.#pdfGeneration
            const ok = await request
            if (!ok && generation === this.#pdfGeneration) {
                this.#pdfLayout = previous.layout
                this.#pdfEnabled = previous.enabled
                this.#pdfResume = previous.resume
                this.#pdfRetry = null
                this.#pdfScroll?.activate('layout')
                this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'ready' } }))
            }
            return ok
        }
        this.#pdfBusy = false
        const oldSpread = this.#index
        this.#index = -1 // force an original spread, even on the same source page
        try { await this.goTo({ index: page }) }
        catch (_) {
            this.#index = oldSpread
            this.#pdfLayout = previous.layout
            this.#pdfEnabled = previous.enabled
            this.#pdfResume = previous.resume
            this.#pdfScroll?.activate('layout')
            return false
        }
        return true
    }
    #pdfLayoutSignature(page) {
        return this.#pdfView.mode === 'spread' ? PDF_SPREAD_SIGNATURE : layoutSignature(this.#pdfLayout, page)
    }
    #pdfFrames() { return [this.#center, this.#pdfCompanion].filter(frame => frame?.crop) }
    #releasePdfUrls(frames = this.#pdfFrames()) {
        for (const frame of frames) {
            if (frame.baseUrl) URL.revokeObjectURL(frame.baseUrl)
            if (frame.detailUrl) URL.revokeObjectURL(frame.detailUrl)
        }
    }
    #pdfBaseRequest(page, region, paired = false) {
        const bounds = this.getBoundingClientRect()
        const width = paired ? (bounds.width - PDF_SPREAD_GAP) / 2 : bounds.width
        const density = devicePixelRatio || 1
        // Ink uses one final bitmap to avoid a second screen refresh.
        const dpr = this.book.sections[page].scan && !this.book.compactPdf
            ? Math.min(density, 1.5) : density
        return { page, region, enhancement: this.#pdfView.enhancement,
            hideWatermarks: this.#pdfView.display?.hideWatermarks,
            width: Math.max(1, width * dpr), height: Math.max(1, bounds.height * dpr) }
    }
    #cancelPdfDetail(page, panel) {
        clearTimeout(this.#pdfDetailTimer)
        this.#pdfDetailGeneration++
        if (this.#pdfDetailRender) {
            this.book.readingRegionRenderer.cancel()
            this.#pdfDetailRender = null
        }
        this.#cancelPdfPrefetch(page, panel)
    }
    #cancelPdfPrefetch(page, panel) {
        clearTimeout(this.#pdfPrefetchTimer)
        this.#pdfPrefetchGeneration++
        if (this.#pdfPrefetchTask) {
            const pending = this.#pdfPendingRaster
            if (!pending || pending.page !== page || pending.panel !== panel) {
                this.book?.readingRegionRenderer?.cancel()
                this.book?.cropRegionRenderer?.cancel()
            }
            this.#pdfPendingRaster = null
            this.#pdfPrefetchTask = null
        }
    }
    #schedulePdfPrefetch(early = false) {
        clearTimeout(this.#pdfPrefetchTimer)
        const direction = this.#pdfTurnDirection
        let target = this.#pdfTurnTarget(direction)
        const generation = ++this.#pdfPrefetchGeneration
        // Only native PDFs opt in. Never probe ordinary ebook chapters here.
        if (!target || !this.book?.sections[target.page]?.loadFrame || this.#pdfScroll || !this.#pdfEnabled ||
            this.#pdfView.mode === 'spread') return
        const active = () => !this.#destroyed && !this.#pdfBusy && this.#pdfEnabled &&
            generation === this.#pdfPrefetchGeneration
        const prepare = async () => {
            try {
                const ahead = early || this.book.compactPdf ? 1 : this.#pdfBudget.ahead
                for (let n = 0; n < ahead && target && active() && this.readerActive; n++) {
                    const {page, panel} = target, started = performance.now()
                    if (!this.book.sections[page]?.loadFrame) break
                    await this.book.sections[page].loadFrame()
                    if (!active()) return
                    const regions = await resolveReadingRegions(this.#pdfLayout, page, this.book,
                        {hideWatermarks: this.#pdfView.display?.hideWatermarks, active})
                    if (!active()) return
                    const request = this.#pdfBaseRequest(page, regions[panel])
                    const promise = this.book.readingRegionRenderer.render(request)
                    this.#pdfPendingRaster = {page, panel, started, key: JSON.stringify(request), promise}
                    let result
                    try { result = await promise }
                    finally {
                        if (this.#pdfPendingRaster?.promise === promise) this.#pdfPendingRaster = null
                    }
                    if (!active()) return
                    if (!result.cacheHit) this.#pdfBudget.record(performance.now() - started)
                    target = adjacentPanel(this.#pdfLayout, this.book.sections.length, page, panel, direction, this.book)
                }
            } catch (_) { /* Optional: a failed prefetch must never change the visible page. */ }
            finally { if (generation === this.#pdfPrefetchGeneration) this.#pdfPrefetchTask = null }
        }
        this.#pdfPrefetchTimer = setTimeout(() => {
            if (active() && this.readerActive) this.#pdfPrefetchTask = prepare()
        }, early ? 30 : this.#pdfBudget.delay)
    }
    #schedulePdfDetail(record = false) {
        this.#pdfViewportDirty ||= record
        this.#cancelPdfDetail()
        if (this.#pdfScroll) { this.#pdfScroll.changed(record); return }
        if (!this.#pdfEnabled || !this.#center?.crop || this.#destroyed || this.#pdfBusy) return
        // At fit size warm just one scan first. Zoom and pan still get detail first.
        const early = !record && this.readerActive && this.#pdfView.mode === 'single' && this.#pdfView.zoom === 1 &&
            !this.book.compactPdf && this.book.sections[this.#pdfPage]?.scan === true
        if (early) this.#schedulePdfPrefetch(true)
        this.#pdfDetailTimer = setTimeout(() => {
            if (this.#pdfViewportDirty) this.#reportLocation('viewport')
            void this.#refreshPdfDetail(early)
        }, early ? 700 : 100)
    }
    async #refreshPdfDetail(early) {
        if (this.#pdfBusy || !this.#pdfEnabled) return
        const generation = ++this.#pdfDetailGeneration
        const active = () => !this.#destroyed && this.#pdfEnabled && generation === this.#pdfDetailGeneration
        // Base and detail share a serial renderer. Don't cancel the next page
        // just to sharpen this one, or let a stalled warm-up block detail forever.
        if (early && this.#pdfPrefetchTask) {
            // Include loadFrame and crop detection: both can still be running
            // before the raster promise exists on large image-only pages.
            await waitForPdf(this.#pdfPrefetchTask, this.#pdfBudget.scanWaitMs).catch(() => {})
            if (!active()) return
            this.#cancelPdfPrefetch()
        }
        for (const frame of this.#pdfFrames()) {
            if (!active()) return
            await this.#refreshPdfFrame(frame, active)
        }
        if (!early && active()) this.#schedulePdfPrefetch()
    }
    async #refreshPdfFrame(frame, active) {
        const { plan } = frame
        if (!plan || frame.iframe.contentDocument.documentElement.dataset.documentImage === 'false') return
        const density = plan.scale * (devicePixelRatio || 1)
        // The initial cropped raster already covers the whole crop. Do not
        // render/encode it again at essentially the same screen resolution.
        if (frame.raster && frame.raster.width / frame.crop.width >= frame.width * density - 2 &&
            frame.raster.height / frame.crop.height >= frame.height * density - 2) return
        let url
        try {
            const region = plan.sourceRegion, dpr = devicePixelRatio || 1
            // Render in source orientation, then rotate both raster and text
            // with the iframe matrix. Never allocate a zoomed whole-page canvas.
            const render = this.book.readingRegionRenderer.render({ page: frame.index, region,
                enhancement: this.#pdfView.enhancement,
                hideWatermarks: this.#pdfView.display?.hideWatermarks,
                width: region.width * frame.width * plan.scale * dpr,
                height: region.height * frame.height * plan.scale * dpr })
            this.#pdfDetailRender = render
            let result
            try { result = await render }
            finally { if (this.#pdfDetailRender === render) this.#pdfDetailRender = null }
            if (!active()) return
            url = URL.createObjectURL(result.blob)
            const img = frame.iframe.contentDocument.createElement('img')
            img.dataset.documentDetail = ''
            img.src = url
            img.alt = ''
            Object.assign(img.style, { position: 'absolute', pointerEvents: 'none', zIndex: '1',
                left: `${region.x * frame.width}px`, top: `${region.y * frame.height}px`,
                width: `${region.width * frame.width}px`, height: `${region.height * frame.height}px` })
            await img.decode()
            if (!active()) return
            frame.detail?.remove()
            // Append after all original nodes to keep existing CFI paths stable.
            frame.iframe.contentDocument.body.append(img)
            frame.detail = img
            bindPdfBitmap(img, region)
            if (frame.detailUrl) URL.revokeObjectURL(frame.detailUrl)
            frame.detailUrl = url
            url = null
            this.dispatchEvent(new CustomEvent('pdf-detail', { detail: { state: 'ready' } }))
        } catch (_) {
            // Keep the bounded base raster visible; later movement/resize retries.
            if (active()) this.dispatchEvent(new CustomEvent('pdf-detail', { detail: { state: 'failed' } }))
        } finally {
            if (url) URL.revokeObjectURL(url)
        }
    }
    #attachPdfPan(frame) {
        const doc = frame.iframe.contentDocument
        attachPdfZoomInput(doc, {
            active: () => this.#pdfEnabled && !this.#pdfBusy && this.readerActive,
            zoom: () => this.#pdfView.zoom,
            setZoom: value => this.zoomPdfView(value),
            pan: (x,y) => this.panPdfView(x,y),
            boxMode: () => this.#pdfBoxZoom,
            onGestureEnd: () => { if (this.#pdfViewportDirty) this.#reportLocation('viewport') },
            box: rect => {
                const frame = this.#center, plan = frame?.plan, bounds = this.getBoundingClientRect()
                if (!plan) return
                frame.center = {x:(rect.x+rect.width/2)/frame.width,y:(rect.y+rect.height/2)/frame.height}
                const swapped = plan.rotation % 180 !== 0
                const width = this.#pdfCompanion ? (bounds.width - PDF_SPREAD_GAP) / 2 : bounds.width
                this.zoomPdfView(this.#pdfView.zoom * Math.min(width/((swapped ? rect.height : rect.width)*plan.scale),
                    bounds.height/((swapped ? rect.width : rect.height)*plan.scale)))
            },
        })
        doc.addEventListener('wheel', event => {
            if (!this.#pdfEnabled || event.ctrlKey || event.metaKey) return
            if (doc.getSelection()?.type === 'Range') return
            this.#focusPdfPage(frame)
            const plan = this.#center?.plan
            const multiplier = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? plan?.height ?? 1 : 1
            if (this.panPdfView(event.deltaX * multiplier, event.deltaY * multiplier)) {
                event.preventDefault()
                event.stopImmediatePropagation()
            }
        }, { passive: false, capture: true })
    }
    #slidePdfPage(frame) {
        const previous = this.#center?.element
        if (!previous?.animate || !this.readerActive || this.#pdfView.mode !== 'single' ||
            !this.hasAttribute('animated') || globalThis.matchMedia?.('(prefers-reduced-motion: reduce)').matches) return
        const step = Math.sign(frame.index - this.#pdfPage || frame.panel - this.#pdfPanel)
        const offset = step * (reverseSinglePage(this.#pdfView) ? -1 : 1) * this.getBoundingClientRect().width
        if (!offset) return

        // Keep the decoded page behind the incoming frame until the slide ends.
        // Do not wait for animation before accepting the next turn.
        const shift = x => ({ transform: `translate3d(${x}px,0,0)` })
        const timing = { duration: 180, easing: 'ease-out' }
        Object.assign(previous.style, { position: 'absolute', pointerEvents: 'none' })
        previous.inert = true
        const exit = previous.animate([shift(0), shift(-offset)], { ...timing, fill: 'forwards' })
        exit.onfinish = exit.oncancel = () => previous.remove()
        frame.element.animate([shift(offset), shift(0)], timing)
        return previous
    }
    async #showPdfPanel(page, panel, reason, anchor, center) {
        if (this.#destroyed || page < 0 || page >= this.book.sections.length) return false
        this.#pdfScroll?.flushPosition()
        if (reason !== 'layout' && this.#pdfViewportDirty && this.pdfRegionLocation && !this.#pdfBusy)
            this.#reportLocation('viewport')
        const previousView = this.#pdfView
        const spread = this.#pdfView.mode === 'spread'
        if (!spread && reason !== 'layout' && typeof anchor !== 'function') {
            const saved = this.#pdfPageViews[`${page}:${panel}`]
            if (saved?.signature === layoutSignature(this.#pdfLayout, page) &&
                Number.isFinite(saved.zoom) && saved.zoom >= 1 && saved.zoom <= 15) {
                this.#pdfView = { ...this.#pdfView, zoom: Math.min(8, saved.zoom) }
                center ??= saved.center
            } else center ??= this.pdfRegionLocation?.center
        }
        if (this.#pdfView.mode === 'scroll') {
            const request = this.#showPdfScroll(page, panel, reason, anchor, center)
            const generation = this.#pdfGeneration
            const ok = await request
            if (!ok && generation === this.#pdfGeneration) this.#pdfView = previousView
            return ok
        }
        if (!spread && !readingRegions(this.#pdfLayout, page)[panel]) return false
        const otherPage = page % 2 ? page - 1 : page + 1
        const paired = spread && otherPage < this.book.sections.length
        const companionCenter = paired && center && reason === 'layout' && this.#pdfCompanion?.index === otherPage
            ? this.#pdfCompanion.center : null
        const generation = ++this.#pdfGeneration
        const pending = this.#pdfPendingRaster
        this.#cancelPdfDetail(page, panel)
        this.#pdfScroll?.suspend()
        this.#pdfBusy = true
        // Only a user turn may accept a follow-up. Jumps and layout changes discard it.
        this.#pdfQueuedTurn = reason === 'page' && !spread && !this.book.compactPdf &&
            this.book.sections[page].loadFrame ? 0 : null
        this.#pdfRetry = () => this.#showPdfPanel(page, panel, reason, anchor, center)
        this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'loading' } }))
        const frames = []
        let committed = false
        const active = () => !this.#destroyed && generation === this.#pdfGeneration
        const checkActive = () => { if (!active()) throw new DOMException('Reader closed', 'AbortError') }
        try {
            const load = async (index, requestedPanel, textAnchor, position) => {
                const loading = performance.now()
                const section = this.book.sections[index]
                const src = await waitForPdf(section.loadFrame ? section.loadFrame() : section.load())
                checkActive()
                const frame = await this.#createFrame('center', { index, src }, true)
                frames.push(frame)
                checkActive()
                const doc = frame.iframe.contentDocument
                const nativeText = doc.documentElement.dataset.documentImage === 'false'
                let fallback = nativeText
                const regions = fallback ? [FULL_PAGE] : await waitForPdf(resolveReadingRegions(this.#pdfLayout, index, this.book,
                    {hideWatermarks: this.#pdfView.display?.hideWatermarks, active, split: !spread}))
                checkActive()
                let shownPanel = fallback || spread ? 0 : requestedPanel
                // Resolve text anchors in original page coordinates before clipping.
                if (typeof textAnchor === 'function' && !nativeText) {
                    Object.assign(frame.iframe.style, { display: 'block', width: `${frame.width}px`, height: `${frame.height}px` })
                    const target = textAnchor(doc)
                    if (typeof target?.getClientRects === 'function') {
                        let rect = [...target.getClientRects()].find(r => r.width > 0 && r.height > 0)
                        if (!rect) {
                            const node = target.startContainer?.nodeType === 3
                                ? target.startContainer.parentElement : target.startContainer
                            if (node?.closest?.('.textLayer')) rect = node.getBoundingClientRect()
                        }
                        if (rect) {
                            const x = (rect.left + Math.min(1, rect.width / 2)) / frame.width
                            const y = (rect.top + rect.height / 2) / frame.height
                            position = { x, y }
                            const found = regions.findIndex(r => x >= r.x && y >= r.y &&
                                x < r.x + r.width && y < r.y + r.height)
                            fallback = found < 0
                            shownPanel = fallback ? 0 : found
                        }
                    }
                }
                const crop = fallback ? FULL_PAGE : regions[shownPanel]
                if (!nativeText) {
                    const request = this.#pdfBaseRequest(index, crop, paired)
                    const started = performance.now()
                    let result, source = 'miss'
                    if (pending?.key === JSON.stringify(request)) {
                        // Give a warm raster a head start, but never leave page
                        // input waiting indefinitely on a background render.
                        const timeout = section.scan ? this.#pdfBudget.scanWaitMs : 1200
                        result = await waitForPdf(pending.promise, timeout).catch(() => null)
                        checkActive()
                        source = result ? 'inflight' : 'retry'
                        if (!result) this.book.readingRegionRenderer.cancel()
                    }
                    result ??= await waitForPdf(this.book.readingRegionRenderer.render(request))
                    checkActive()
                    const rendered = performance.now()
                    if (result.cacheHit) source = 'hit'
                    if (section.scan && !result.cacheHit)
                        this.#pdfBudget.record(rendered - (source === 'inflight' ? pending.started : started))
                    frame.raster = {width: result.width, height: result.height}
                    frame.baseUrl = URL.createObjectURL(result.blob)
                    const img = doc.querySelector('[data-document-base]') ?? doc.querySelector('img')
                    img.src = frame.baseUrl
                    // Keep original text/annotation DOM and its CFI paths.
                    Object.assign(img.style, { position: 'absolute',
                        left: `${crop.x * frame.width}px`, top: `${crop.y * frame.height}px`,
                        width: `${crop.width * frame.width}px`, height: `${crop.height * frame.height}px` })
                    await waitForPdf(img.decode())
                    checkActive()
                    const decoded = performance.now()
                    if (section.scan && (decoded - loading >= 350 || source === 'retry'))
                        console.log(`PDF turn page=${index + 1} cache=${source} frame_ms=${Math.round(started - loading)}` +
                            ` render_ms=${Math.round(rendered - started)} decode_ms=${Math.round(decoded - rendered)}`)
                    bindPdfBitmap(img, crop)
                }
                doc.pdfRegion = true
                return Object.assign(frame, { crop, center: position, panel: shownPanel, fallback })
            }
            // The raster renderer cancels the previous request when a new one starts.
            const frame = await load(page, panel, anchor, center)
            const companion = paired ? await load(otherPage, 0, null, companionCenter) : null
            // A touch belongs to its starting iframe. Keep it alive through
            // touchend so a quick reversal reaches the renderer's turn queue.
            checkActive()
            const swipe = this.#pdfSwipeEnd
            this.#pdfSwipeEnd = null
            if (reason === 'page' && swipe) {
                await waitForPdf(swipe, 350).catch(() => {})
                checkActive()
            }
            this.#pdfScroll?.destroy()
            this.#pdfScroll = null
            this.#releasePdfUrls()
            const outgoing = reason === 'page' && this.#slidePdfPage(frame)
            // Reparenting an iframe reloads its browsing context.
            for (const child of [...this.#root.children])
                if (child !== outgoing && child.localName !== 'style' && !frames.some(item => item.element === child)) child.remove()
            this.#left = this.#right = null
            this.#center = frame
            this.#pdfCompanion = companion
            this.#side = 'center'
            // Learn only from completed turns, including panels on the same page.
            if (reason === 'page')
                this.#pdfTurnDirection = Math.sign(page - this.#pdfPage || frame.panel - this.#pdfPanel) || 1
            this.#pdfPage = page
            this.#pdfPanel = frame.panel
            this.#pdfFallback = frame.fallback
            for (const item of frames) Object.assign(item.element.style, { position: '', visibility: '' })
            this.#render()
            // Announce the active page last to the shared selection tools.
            for (const item of frames.slice().reverse()) {
                const doc = item.iframe.contentDocument
                if (companion) {
                    const focus = () => this.#focusPdfPage(item)
                    for (const type of ['pointerdown', 'touchstart', 'mousedown', 'focusin'])
                        doc.addEventListener(type, focus, {capture: true, passive: true})
                }
                this.#attachPdfPan(item)
                attachDocumentGestures(doc,
                    () => ({...this.#pdfView, display: {...this.#pdfView.display, swipeMenu: false}}),
                    direction => direction > 0 ? this.next() : this.prev(),
                    () => this.dispatchEvent(new CustomEvent('document-menu')),
                    end => { this.#pdfSwipeEnd = end })
                this.dispatchEvent(new CustomEvent('load', { detail: { doc, index: item.index } }))
            }
            committed = true
            this.#reportLocation(reason)
            this.#pdfRetry = null
            this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'ready' } }))
            return true
        } catch (error) {
            if (active()) {
                this.book.readingRegionRenderer.cancel()
                this.book.cropRegionRenderer?.cancel()
                this.#pdfScroll?.activate('layout')
                this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'failed' } }))
            }
            return false
        } finally {
            if (!committed) {
                for (const frame of frames) frame.element.remove()
                this.#releasePdfUrls(frames)
            }
            if (active() && !committed) this.#pdfView = previousView
            if (active()) {
                this.#pdfBusy = false
                const direction = this.#pdfQueuedTurn
                this.#pdfQueuedTurn = null
                this.#schedulePdfDetail()
                if (committed && direction && this.readerActive) void this.#movePdfPanel(direction)
            }
        }
    }
    #focusPdfPage(frame) {
        if (this.#pdfBusy || this.#pdfCompanion !== frame) return
        this.#pdfCompanion = this.#center
        this.#center = frame
        this.#pdfPage = frame.index
        this.#pdfFallback = frame.fallback
        this.dispatchEvent(new CustomEvent('activate', { detail: { doc: frame.iframe.contentDocument, index: frame.index } }))
        this.#reportLocation('focus')
    }
    async #showPdfScroll(page, panel, reason, anchor, center) {
        const generation = ++this.#pdfGeneration
        this.#cancelPdfDetail()
        this.book.readingRegionRenderer.cancel()
        this.#pdfScroll?.suspend()
        this.#pdfBusy = true
        this.#pdfRetry = () => this.#showPdfScroll(page, panel, reason, anchor, center)
        this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'loading' } }))
        const flow = new PdfScrollReader({ book: this.book, layout: this.#pdfLayout, view: this.#pdfView,
            canAnimate: () => this.readerActive && this.hasAttribute('animated'),
            canPrepare: () => this.readerActive,
            setZoom: value => this.zoomPdfView(value),
            boxMode: () => this.#pdfBoxZoom,
            pageViews: this.#pdfPageViews,
            bounds: () => this.getBoundingClientRect(),
            createFrame: (index, src, parent, before) => this.#createFrame('center', { index, src }, true, parent, before),
            onLoad: (doc, index) => this.dispatchEvent(new CustomEvent('load', { detail: { doc, index } })),
            onRelocate: reason => this.#reportLocation(reason),
            onState: state => this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state } })) })
        Object.assign(flow.element.style, { position: 'absolute', visibility: 'hidden' })
        this.#root.append(flow.element)
        const active = () => !this.#destroyed && generation === this.#pdfGeneration
        let committed = false
        try {
            if (!await flow.open(page, panel, anchor, center) || !active()) return false
            this.#pdfScroll?.destroy()
            this.#pdfScroll = flow
            this.#releasePdfUrls()
            for (const child of [...this.#root.children])
                if (child !== flow.element && child.localName !== 'style') child.remove()
            Object.assign(flow.element.style, { position: 'relative', visibility: '' })
            this.#left = this.#right = this.#center = null
            this.#pdfCompanion = null
            committed = true
            this.#pdfRetry = null
            flow.activate(reason)
            this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'ready' } }))
            return true
        } catch (_) {
            if (active()) {
                this.#pdfScroll?.activate('layout')
                this.dispatchEvent(new CustomEvent('chapter-state', { detail: { state: 'failed' } }))
            }
            return false
        } finally {
            if (!committed) flow.destroy()
            if (active()) this.#pdfBusy = false
        }
    }
    retryNavigation() { return this.#pdfRetry ? this.#pdfRetry() : this.#pdfScroll?.retry() }
    constructor() {
        super()

        this.addEventListener('load', ({ detail: { doc, index } }) => {
            this.#applyPdfTheme(doc, index)
            // PDF text/OCR stays in source-page coordinates; keep marks inside
            // that iframe so crop, zoom and rotation transform them together.
            if (!this.book.sections[index]?.loadFrame || this.#overlayers.has(doc)) return
            this.getContents() // Dispose layers belonging to recycled frames.
            this.dispatchEvent(new CustomEvent('create-overlayer', { detail: {
                doc, index, attach: overlayer => {
                    this.#overlayers.set(doc, overlayer)
                    overlayer.element.style.zIndex = '4'
                    doc.body.append(overlayer.element)
                },
            } }))
        })

        const css = `:host {
            width: 100%;
            height: 100%;
            display: flex;
            justify-content: center;
            align-items: center;
            position: relative;
        }
        :host([animated]) { overflow: hidden; }`
        if (typeof CSSStyleSheet === 'function' &&
            typeof CSSStyleSheet.prototype.replaceSync === 'function' &&
            'adoptedStyleSheets' in this.#root) {
            const sheet = new CSSStyleSheet()
            sheet.replaceSync(css)
            this.#root.adoptedStyleSheets = [sheet]
        } else {
            const style = document.createElement('style')
            style.textContent = css
            this.#root.append(style)
        }

        this.#observer.observe(this)
    }
    async #createFrame(position, { index, src }, deferred = false, parent = this.#root, before = null) {
        const element = document.createElement('div')
        const iframe = document.createElement('iframe')
        element.append(iframe)
        if (deferred) Object.assign(element.style, { position: 'absolute', visibility: 'hidden' })
        Object.assign(iframe.style, {
            border: '0',
            display: 'none',
            overflow: 'hidden',
        })
        iframe.setAttribute('sandbox', bookFrameSandbox())
        iframe.setAttribute('scrolling', 'no')
        iframe.setAttribute('part', 'filter')
        parent.insertBefore(element, before)
        if (!src) return { blank: true, element, iframe }
        return new Promise((resolve, reject) => {
            const timeout = setTimeout(() => {
                iframe.removeEventListener('load', onload)
                element.remove()
                reject(new Error('PDF frame load timed out'))
            }, 15000)
            const onload = () => {
                if (iframe.contentDocument?.URL !== src) return
                clearTimeout(timeout)
                iframe.removeEventListener('load', onload)
                const doc = iframe.contentDocument
                this.#applyPdfTheme(doc, index)
                doc.position = position
                if (!deferred) this.dispatchEvent(new CustomEvent('load', { detail: { doc, index } }))
                const { width, height } = getViewport(doc, this.defaultViewport)
                resolve({
                    element, iframe, index,
                    width: parseFloat(width),
                    height: parseFloat(height),
                })
            }
            iframe.addEventListener('load', onload)
            iframe.src = src
        })
    }
    #render(side = this.#side) {
        if (this.#destroyed || !this.isConnected) return
        if (this.#pdfScroll) { this.#pdfScroll.resize(this.#pdfView); return }
        if (!side) return
        const left = this.#left ?? {}
        const right = this.#center ?? this.#right
        const target = side === 'left' ? left : right
        const { width, height } = this.getBoundingClientRect()
        if (this.#center?.crop) {
            const paneWidth = this.#pdfCompanion ? (width - PDF_SPREAD_GAP) / 2 : width
            if (paneWidth <= 0 || height <= 0) return
            for (const frame of this.#pdfFrames()) {
                const plan = pdfViewport({ pageWidth: frame.width, pageHeight: frame.height,
                    width: paneWidth, height, crop: frame.crop, view: this.#pdfView, center: frame.center })
                frame.plan = plan
                frame.center = plan.center
                const doc = frame.iframe.contentDocument
                doc.scale = plan.scale
                doc.pdfClientPoint = (x, y) => {
                    const rect = frame.element.getBoundingClientRect(), [a, b, c, d, e, f] = plan.matrix
                    return { x: rect.left + a * x + c * y + e, y: rect.top + b * x + d * y + f }
                }
                Object.assign(frame.iframe.style, { width: `${frame.width}px`, height: `${frame.height}px`,
                    transform: `matrix(${plan.matrix.join(',')})`,
                    transformOrigin: 'top left', display: 'block' })
                Object.assign(frame.element.style, { width: `${plan.width}px`, height: `${plan.height}px`,
                    order: String(frame.index), marginLeft: this.#pdfCompanion && frame.index % 2 ? `${PDF_SPREAD_GAP}px` : '',
                    flexShrink: '0', overflow: 'hidden', display: 'block',
                    outline: this.#pdfView.display?.border ? '1px solid #888' : '',
                    filter: this.#pdfView.display?.grayscale ? 'grayscale(1)' : '' })
            }
            return
        }
        const portrait = this.spread !== 'both' && this.spread !== 'portrait'
            && height > width
        this.#portrait = portrait
        const blankWidth = left.width ?? right.width
        const blankHeight = left.height ?? right.height

        const scale = portrait || this.#center
            ? Math.min(
                width / (target.width ?? blankWidth),
                height / (target.height ?? blankHeight))
            : Math.min(
                width / ((left.width ?? blankWidth) + (right.width ?? blankWidth)),
                height / Math.max(
                    left.height ?? blankHeight,
                    right.height ?? blankHeight))

        const transform = frame => {
            const { element, iframe, width, height, blank } = frame
            iframe.contentDocument.scale = scale
            Object.assign(iframe.style, {
                width: `${width}px`,
                height: `${height}px`,
                transform: `scale(${scale})`,
                transformOrigin: 'top left',
                display: blank ? 'none' : 'block',
            })
            Object.assign(element.style, {
                width: `${(width ?? blankWidth) * scale}px`,
                height: `${(height ?? blankHeight) * scale}px`,
                overflow: 'hidden',
                display: 'block',
            })
            if (portrait && frame !== target) {
                element.style.display = 'none'
            }
        }
        if (this.#center) {
            transform(this.#center)
        } else {
            transform(left)
            transform(right)
        }
    }
    async #showSpread({ left, right, center, side }) {
        let nextLeft, nextRight, nextCenter
        try {
            if (center) nextCenter = await this.#createFrame('center', center, true)
            else {
                nextLeft = await this.#createFrame('left', left, true)
                nextRight = await this.#createFrame('right', right, true)
            }
            if (this.#destroyed) throw new Error('Reader closed')
            const frames = [nextLeft, nextRight, nextCenter].filter(Boolean)
            this.#pdfScroll?.destroy()
            this.#pdfScroll = null
            this.#releasePdfUrls()
            this.#pdfCompanion = null
            for (const child of [...this.#root.children])
                if (child.localName !== 'style' && !frames.some(frame => frame.element === child)) child.remove()
            this.#left = nextLeft
            this.#right = nextRight
            this.#center = nextCenter
            this.#side = nextCenter ? 'center' : nextLeft.blank ? 'right'
                : nextRight.blank ? 'left' : side
            for (const frame of frames) Object.assign(frame.element.style, { position: '', visibility: '' })
            this.#render()
            for (const frame of frames) if (!frame.blank)
                this.dispatchEvent(new CustomEvent('load', { detail: { doc: frame.iframe.contentDocument, index: frame.index } }))
        } catch (error) {
            for (const frame of [nextLeft, nextRight, nextCenter]) frame?.element.remove()
            throw error
        }
    }
    #goLeft() {
        if (this.#center || this.#left?.blank) return
        if (this.#portrait && this.#left?.element?.style?.display === 'none') {
            this.#right.element.style.display = 'none'
            this.#left.element.style.display = 'block'
            this.#side = 'left'
            return true
        }
    }
    #goRight() {
        if (this.#center || this.#right?.blank) return
        if (this.#portrait && this.#right?.element?.style?.display === 'none') {
            this.#left.element.style.display = 'none'
            this.#right.element.style.display = 'block'
            this.#side = 'right'
            return true
        }
    }
    open(book) {
        this.book = book
        this.#autoAt = Date.now()
        this.#autoTimer = setInterval(async () => {
            const seconds = this.#pdfView.display?.autoSeconds ?? 0
            if (!seconds || !this.#pdfEnabled || this.#pdfBusy || !this.readerActive ||
                document.visibilityState === 'hidden' || this.getContents().some(x => x.doc.getSelection()?.type === 'Range')) {
                this.#autoAt = Date.now(); return
            }
            if (Date.now()-this.#autoAt >= seconds*1000) { this.#autoAt=Date.now(); await this.next() }
        }, 1000)
        const { rendition } = book
        this.spread = rendition?.spread
        this.defaultViewport = rendition?.viewport

        const rtl = book.dir === 'rtl'
        const ltr = !rtl
        this.rtl = rtl

        if (rendition?.spread === 'none')
            this.#spreads = book.sections.map(section => ({ center: section }))
        else this.#spreads = book.sections.reduce((arr, section) => {
            const last = arr[arr.length - 1]
            const { linear, pageSpread } = section
            if (linear === 'no') return arr
            const newSpread = () => {
                const spread = {}
                arr.push(spread)
                return spread
            }
            if (pageSpread === 'center') {
                const spread = last.left || last.right ? newSpread() : last
                spread.center = section
            }
            else if (pageSpread === 'left') {
                const spread = last.center || last.left || ltr ? newSpread() : last
                spread.left = section
            }
            else if (pageSpread === 'right') {
                const spread = last.center || last.right || rtl ? newSpread() : last
                spread.right = section
            }
            else if (ltr) {
                if (last.center || last.right) newSpread().left = section
                else if (last.left) last.right = section
                else last.left = section
            }
            else {
                if (last.center || last.left) newSpread().right = section
                else if (last.right) last.left = section
                else last .right = section
            }
            return arr
        }, [{}])
    }
    get index() {
        if (this.#pdfEnabled && this.#pdfScroll) return this.#pdfScroll.location?.page ?? -1
        if (this.#pdfEnabled) return this.#pdfPage
        const spread = this.#spreads[this.#index]
        const section = spread?.center ?? (this.#side === 'left'
            ? spread?.left ?? spread?.right : spread?.right ?? spread?.left)
        return this.book.sections.indexOf(section)
    }
    #reportLocation(reason) {
        this.#pdfViewportDirty = false
        const region = this.pdfRegionLocation
        if (region?.zoom) this.#pdfView = {...this.#pdfView, zoom:region.zoom}
        if (region && region.signature !== 'original-target' && region.signature !== PDF_SPREAD_SIGNATURE)
            this.#pdfPageViews[`${region.page}:${region.panel}`] = { ...region }
        this.dispatchEvent(new CustomEvent('relocate', { detail:
            { reason, range: null, index: this.index,
                fraction: region ? region.panel / region.total : 0,
                size: region ? 1 / region.total : 1, pdfRegion: region,
                readingAction: ['page', 'navigation', 'viewport'].includes(reason) } }))
    }
    getSpreadOf(section) {
        const spreads = this.#spreads
        for (let index = 0; index < spreads.length; index++) {
            const { left, right, center } = spreads[index]
            if (left === section) return { index, side: 'left' }
            if (right === section) return { index, side: 'right' }
            if (center === section) return { index, side: 'center' }
        }
    }
    async goToSpread(index, side, reason) {
        if (index < 0 || index > this.#spreads.length - 1) return
        if (index === this.#index) {
            this.#side = side ?? this.#side
            this.#render()
            this.#reportLocation(reason)
            return
        }
        this.#index = index
        const spread = this.#spreads[index]
        if (spread.center) {
            const index = this.book.sections.indexOf(spread.center)
            const src = await spread.center?.load?.()
            await this.#showSpread({ center: { index, src } })
        } else {
            const indexL = this.book.sections.indexOf(spread.left)
            const indexR = this.book.sections.indexOf(spread.right)
            const srcL = await spread.left?.load?.()
            const srcR = await spread.right?.load?.()
            const left = { index: indexL, src: srcL }
            const right = { index: indexR, src: srcR }
            await this.#showSpread({ left, right, side })
        }
        this.#reportLocation(reason)
    }
    async select(target) {
        await this.goTo(target)
        // TODO
    }
    async goTo(target) {
        const { book } = this
        const resolved = await target
        const section = book.sections[resolved.index]
        if (!section) return
        if (this.#pdfEnabled) {
            if (this.#pdfModeChanging) return false
            const panel = restoredPanel(this.#pdfLayout, resolved.index, this.#pdfResume)
            const center = this.#pdfResume?.page === resolved.index &&
                this.#pdfResume?.signature === this.#pdfLayoutSignature(resolved.index)
                ? this.#pdfResume.center : null
            this.#pdfResume = null
            return this.#showPdfPanel(resolved.index, panel, 'navigation', resolved.textAnchor ? resolved.anchor : null, center)
        }
        const { index, side } = this.getSpreadOf(section)
        await this.goToSpread(index, side, 'navigation')
    }
    async next() {
        if (this.#pdfEnabled && this.#pdfScroll) return this.panPdfView(0, this.getBoundingClientRect().height * .8)
        if (this.#pdfEnabled) return this.#movePdfPanel(1)
        const s = this.rtl ? this.#goLeft() : this.#goRight()
        if (s) this.#reportLocation('page')
        else return this.goToSpread(this.#index + 1, this.rtl ? 'right' : 'left', 'page')
    }
    async prev() {
        if (this.#pdfEnabled && this.#pdfScroll) return this.panPdfView(0, -this.getBoundingClientRect().height * .8)
        if (this.#pdfEnabled) return this.#movePdfPanel(-1)
        const s = this.rtl ? this.#goRight() : this.#goLeft()
        if (s) this.#reportLocation('page')
        else return this.goToSpread(this.#index - 1, this.rtl ? 'left' : 'right', 'page')
    }
    #movePdfPanel(direction) {
        if (this.#pdfBusy) {
            if (this.#pdfQueuedTurn != null && this.readerActive) this.#pdfQueuedTurn = direction
            return false
        }
        const frame = this.#center, plan = frame?.plan
        if (normalizeDocumentDisplay(this.#pdfView.display).tapPan && plan) {
            const crop=frame.crop
            // Page-space vertical traversal after rotation; only consume a
            // page turn while there is an unread part of the current viewport.
            const top=plan.visible.y,bottom=top+plan.visible.height
            const target=pdfViewport({pageWidth:frame.width,pageHeight:frame.height,
                width:this.#pdfCompanion ? (this.clientWidth - PDF_SPREAD_GAP) / 2 : this.clientWidth,
                height:this.clientHeight,crop,view:this.#pdfView,
                center:panPdfViewport(plan,0,direction*this.clientHeight*.8)})
            if (Math.abs(target.visible.y-top)>.00001 && bottom>top) return this.panPdfView(0,direction*this.clientHeight*.8)
        }
        if (this.#pdfView.mode === 'spread') {
            if (this.#pdfPage < 0) return direction > 0 && this.#showPdfPanel(0, 0, 'page')
            const page = this.#pdfPage - this.#pdfPage % 2 + direction * 2
            return this.#showPdfPanel(page, 0, 'page')
        }
        const target = this.#pdfTurnTarget(direction)
        return target ? this.#showPdfPanel(target.page, target.panel, 'page') : false
    }
    #pdfTurnTarget(direction) {
        if (this.#pdfFallback) {
            const page = this.#pdfPage + direction
            if (page < 0 || page >= this.book.sections.length) return null
            return {page, panel: direction > 0 ? 0 : readingRegions(this.#pdfLayout, page, this.book).length - 1}
        }
        return adjacentPanel(this.#pdfLayout, this.book.sections.length,
            this.#pdfPage, this.#pdfPanel, direction, this.book)
    }
    #adjacentSection(direction) {
        let index = this.index + direction
        while (index >= 0 && index < this.book.sections.length) {
            if (this.book.sections[index].linear !== 'no') return this.goTo({ index })
            index += direction
        }
    }
    prevSection() { return this.#adjacentSection(-1) }
    nextSection() { return this.#adjacentSection(1) }
    getContents() {
        const contents = this.#pdfScroll ? this.#pdfScroll.getContents()
            : [this.#left, this.#center, this.#pdfCompanion, this.#right].filter(frame => frame && !frame.blank)
            .map(frame => ({ doc: frame.iframe.contentDocument, index: frame.index }))
        const documents = new Set(contents.map(x => x.doc))
        for (const [doc, overlayer] of this.#overlayers) if (!documents.has(doc)) {
            overlayer.destroy()
            this.#overlayers.delete(doc)
        }
        return contents.map(item => ({ ...item, overlayer: this.#overlayers.get(item.doc) }))
    }
    destroy() {
        this.#pdfScroll?.flushPosition()
        if (this.#pdfViewportDirty && this.pdfRegionLocation && !this.#pdfBusy) this.#reportLocation('viewport')
        this.#destroyed = true
        for (const overlayer of this.#overlayers.values()) overlayer.destroy()
        this.#overlayers.clear()
        clearInterval(this.#autoTimer)
        this.#pdfGeneration++
        this.#cancelPdfDetail()
        this.#pdfScroll?.destroy()
        this.#releasePdfUrls()
        this.#observer.unobserve(this)
        this.book?.releasePageResources?.()
    }
}

customElements.define('foliate-fxl', FixedLayout)
