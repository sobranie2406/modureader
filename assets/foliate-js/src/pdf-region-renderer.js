import { FULL_PAGE, validateRegion, normalizeRotation, rotateRegion } from './document-regions.js'
import { normalizeEnhancement, hasEnhancement, enhanceImage, detectContentCrop } from './document-image-processing.js'

const abortError = () => new DOMException('PDF region request cancelled', 'AbortError')
const check = signal => { if (signal.aborted) throw abortError() }

const androidWebView = () => /Android/i.test(globalThis.navigator?.userAgent ?? '')
// Some Android WebViews defer BOTH toBlob and convertToBlob for seconds. Use
// a bounded, lossless synchronous encoder there; other platforms stay async.
export const createDocumentCanvas = () => !androidWebView() && typeof OffscreenCanvas === 'function'
    ? new OffscreenCanvas(1, 1) : document.createElement('canvas')
export const encodeDocumentCanvas = async canvas => {
    // Keep Android synchronous encoding within 2MP; larger backing pages use
    // asynchronous lossless encoding rather than blocking touch handling.
    if (androidWebView() && typeof canvas.toDataURL === 'function' &&
        canvas.width > 0 && canvas.height > 0 &&
        canvas.width <= 2048 && canvas.height <= 2048 &&
        canvas.width * canvas.height <= 2097152) {
        const data = canvas.toDataURL('image/png')
        const prefix = 'data:image/png;base64,'
        if (!data.startsWith(prefix)) throw new Error('PDF region encoding failed')
        const binary = atob(data.slice(prefix.length))
        const bytes = new Uint8Array(binary.length)
        for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i)
        return new Blob([bytes], {type: 'image/png'})
    }
    return typeof canvas.convertToBlob === 'function'
        ? canvas.convertToBlob({type: 'image/png'})
        : new Promise((resolve, reject) => canvas.toBlob(blob =>
            blob ? resolve(blob) : reject(new Error('PDF region encoding failed')), 'image/png'))
}

// A virtual full-page viewport, but ONLY the requested visible rectangle gets
// a bitmap. High zoom must never allocate a full-page high-resolution canvas.
export const regionRenderPlan = (page, { region = FULL_PAGE, rotation = 0,
    width = 1200, height = 1200 } = {}, highResolution = false) => {
    region = validateRegion(region)
    rotation = normalizeRotation(rotation)
    if (![width, height].every(value => Number.isFinite(value) && value > 0))
        throw new RangeError('Invalid output dimensions')
    const original = page.getViewport({ scale: 1 })
    const base = page.getViewport({ scale: 1, rotation: normalizeRotation(original.rotation + rotation) })
    const regionWidth = base.width * region.width, regionHeight = base.height * region.height
    if (![regionWidth, regionHeight].every(value => Number.isFinite(value) && value > 0))
        throw new RangeError('Invalid PDF page dimensions')
    // Scroll bases cover ordinary screen-density pages before display.
    const maxSide = highResolution ? 4096 : 2048
    const maxPixels = highResolution ? 8388608 : 2097152
    const scale = Math.min(width / regionWidth, height / regionHeight,
        maxSide / regionWidth, maxSide / regionHeight, Math.sqrt(maxPixels / (regionWidth * regionHeight)))
    const viewport = page.getViewport({ scale, rotation: base.rotation })
    // Floor (rather than ceil) keeps the hard pixel budget even at its boundary.
    const outputWidth = Math.max(1, Math.floor(regionWidth * scale))
    const outputHeight = Math.max(1, Math.floor(regionHeight * scale))
    return { viewport, width: outputWidth, height: outputHeight,
        transform: [1, 0, 0, 1, -region.x * viewport.width, -region.y * viewport.height],
        region, sourceRegion: rotateRegion(region, -rotation), rotation }
}

export const createPdfRegionRenderer = (pdf, {
    createCanvas = createDocumentCanvas,
    encode = encodeDocumentCanvas,
    cacheRaster = false,
    cacheBytesLimit = 8 * 1024 * 1024,
    highResolution = false,
} = {}) => {
    let current, currentRequest, currentSignal, currentPromise, tail = Promise.resolve(), generation = 0
    // Editor only: one immutable unprocessed raster, <= 2MP / 8MiB. Changing
    // enhancement parameters must not decode/rasterize the PDF again.
    let originalRaster
    const cache = new Map()
    let cacheBytes = 0
    const watermarkGroups = async () => {
        const config = await pdf.getOptionalContentConfig?.()
        return Object.entries(config?.getGroups() ?? {}).filter(([, group]) =>
            /watermark|水印/i.test(group.name ?? '')).map(([id, group]) => ({id, name:group.name}))
    }
    const cancel = () => current?.abort()
    const clear = () => { generation++; cancel(); cache.clear(); cacheBytes = 0; originalRaster = null }
    const info = async (page = 0) => {
        if (!Number.isInteger(page) || page < 0 || page >= pdf.numPages)
            throw new RangeError('PDF page out of bounds')
        const version = generation
        const viewport = (await pdf.getPage(page + 1)).getViewport({ scale: 1 })
        if (version !== generation) throw abortError()
        const watermarks = await watermarkGroups()
        if (version !== generation) throw abortError()
        return { page, total: pdf.numPages, width: viewport.width, height: viewport.height, watermarks }
    }
    const render = (request, { signal } = {}) => {
        const requestKey = JSON.stringify(request)
        if (current && !current.signal.aborted && currentRequest === requestKey && currentSignal === signal)
            return currentPromise
        cancel()
        const controller = new AbortController(), version = generation
        current = controller; currentRequest = requestKey; currentSignal = signal
        const abort = () => controller.abort()
        signal?.addEventListener('abort', abort, { once: true })
        if (signal?.aborted) abort()
        // WebView may never call back from an obsolete canvas encode. Let
        // cancellation release the serialized render queue without that callback.
        const pending = tail.then(async () => {
            check(controller.signal)
            const pageNumber = request.page
            if (!Number.isInteger(pageNumber) || pageNumber < 0 || pageNumber >= pdf.numPages)
                throw new RangeError('PDF page out of bounds')
            const cancelled = new Promise((_, reject) => {
                controller.signal.addEventListener('abort', () => reject(abortError()), { once: true })
            })
            const page = await Promise.race([pdf.getPage(pageNumber + 1), cancelled])
            check(controller.signal)
            const plan = regionRenderPlan(page, request, highResolution)
            const enhancement = normalizeEnhancement(request.enhancement)
            if (request.analyzeCrop && (plan.rotation !== 0 || Object.keys(FULL_PAGE).some(k => plan.region[k] !== FULL_PAGE[k])))
                throw new RangeError('Crop detection requires an unrotated full page')
            const key = JSON.stringify([pageNumber, plan.region, plan.rotation,
                plan.viewport.scale, plan.width, plan.height, enhancement, request.analyzeCrop === true, request.margin ?? .03,
                request.hideWatermarks === true, request.detectionOnly === true])
            const rasterKey = JSON.stringify([pageNumber, plan.region, plan.rotation,
                plan.viewport.scale, plan.width, plan.height, request.hideWatermarks === true])
            if (cache.has(key)) {
                const result = cache.get(key)
                cache.delete(key); cache.set(key, result)
                return { ...result, cacheHit: true }
            }
            const canvas = createCanvas()
            let task
            const cancelTask = () => task?.cancel()
            controller.signal.addEventListener('abort', cancelTask, { once: true })
            try {
                canvas.width = plan.width; canvas.height = plan.height
                const canvasContext = canvas.getContext('2d')
                if (!canvasContext) throw new Error('PDF canvas unavailable')
                const cachedRaster = cacheRaster && originalRaster?.key === rasterKey ? originalRaster.pixels : null
                if (cachedRaster) canvasContext.putImageData(cachedRaster, 0, 0)
                else {
                let optionalContentConfigPromise
                if (request.hideWatermarks === true && pdf.getOptionalContentConfig) {
                    // Fresh config per render: never mutate original-page or
                    // other reader instances. Only explicitly named OCGs.
                    const config = await Promise.race([pdf.getOptionalContentConfig(), cancelled])
                    for (const [id, group] of Object.entries(config?.getGroups() ?? {}))
                        if (/watermark|水印/i.test(group.name ?? '')) config.setVisibility(id, false)
                    optionalContentConfigPromise = Promise.resolve(config)
                    check(controller.signal)
                }
                // Use the full virtual page size so zoomed crops retain their source detail.
                const side = Math.max(plan.viewport.width, plan.viewport.height)
                const scanLimit = androidWebView() && side <= 4096 ? (side <= 2048 ? 2048 : 4096) : 0
                task = page.render({ canvasContext, viewport: plan.viewport, optionalContentConfigPromise, scanLimit,
                    transform: plan.transform, intent: 'print', background: 'rgb(255,255,255)' })
                await Promise.race([task.promise, cancelled])
                check(controller.signal)
                if (cacheRaster) originalRaster = {key: rasterKey,
                    pixels: canvasContext.getImageData(0, 0, plan.width, plan.height)}
                }
                let cropDetection
                if (request.analyzeCrop || hasEnhancement(enhancement)) {
                    const pixels = canvasContext.getImageData(0, 0, plan.width, plan.height)
                    if (request.analyzeCrop) cropDetection = await detectContentCrop(pixels,
                        {margin:request.margin ?? .03, signal:controller.signal})
                    if (hasEnhancement(enhancement)) {
                        await enhanceImage(pixels, enhancement, {signal:controller.signal})
                        canvasContext.putImageData(pixels, 0, 0)
                    }
                }
                // Per-page reading only needs coordinates, not an encoded PNG
                // retained in another image cache. The canvas is freed below.
                if (request.detectionOnly && cropDetection) {
                    check(controller.signal)
                    return {page: pageNumber, width: plan.width, height: plan.height, cropDetection}
                }
                const blob = await Promise.race([encode(canvas), cancelled])
                check(controller.signal)
                if (version !== generation) throw abortError()
                const result = { blob, page: pageNumber, width: plan.width, height: plan.height,
                    region: plan.region, sourceRegion: plan.sourceRegion, rotation: plan.rotation,
                    ...(cropDetection ? {cropDetection} : {}) }
                if (blob.size <= cacheBytesLimit) {
                    cache.set(key, result); cacheBytes += blob.size
                    while (cache.size > 4 || cacheBytes > cacheBytesLimit) {
                        const oldest = cache.keys().next().value
                        cacheBytes -= cache.get(oldest).blob.size; cache.delete(oldest)
                    }
                }
                return result
            } catch (error) {
                if (controller.signal.aborted) throw abortError()
                throw error
            } finally {
                controller.signal.removeEventListener('abort', cancelTask)
                canvas.width = 0; canvas.height = 0
            }
        }).finally(() => {
            signal?.removeEventListener('abort', abort)
            if (current === controller) current = currentRequest = currentSignal = currentPromise = null
        })
        currentPromise = pending
        // The serialization tail must not retain a completed bitmap after cache clear.
        tail = pending.then(() => {}, () => {})
        return pending
    }
    return { info, render, cancel, clear }
}
