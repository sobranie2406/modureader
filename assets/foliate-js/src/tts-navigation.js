class SpeechChapterTimeout extends Error {
    constructor() {
        super('TTS chapter text loading timed out; retry from the current sentence')
        this.name = 'SpeechChapterTimeout'
    }
}

// Only the consumer advances the cursor. Serialize WebView calls and invalidate
// queued work on stop; never recurse indefinitely at the last/empty chapter.
export class TtsNavigator {
    #tail = Promise.resolve()
    #generation = 0
    #pendingReads = new Set()
    constructor(getView, { navigationTimeoutMs = 5000, retryDelayMs = 50,
        chapterTimeoutMs = 15000 } = {}) {
        this.getView = getView
        this.navigationTimeoutMs = navigationTimeoutMs
        this.retryDelayMs = retryDelayMs
        this.chapterTimeoutMs = chapterTimeoutMs
    }
    stop() {
        this.#generation++
        // Invalidating a generation alone cannot release #tail if ZIP/document
        // extraction never settles. Cancel the wait as well as its late result.
        for (const cancel of this.#pendingReads) cancel()
    }
    start(range) { return this.move(1, { start: true, range }) }
    startFromCfi(cfi, { preserveReadingPosition = false } = {}) {
        this.stop() // invalidate queued speech from the old selection/session
        return this.move(1, { start: true, cfi, preserveReadingPosition })
    }
    async #waitForTranslation(result, generation) {
        let cancel
        const tts = this.getView().tts
        const stopped = new Promise(resolve => {
            cancel = () => { tts.cancelPending(); resolve('') }
        })
        this.#pendingReads.add(cancel)
        try {
            const text = await Promise.race([result, stopped])
            return generation === this.#generation ? text : ''
        } finally { this.#pendingReads.delete(cancel) }
    }
    async #loadDetachedSection(view, index, generation) {
        // Retry only a timed-out text extraction, never advance to a different
        // chapter. Each attempt owns its commit guard: an old extraction must
        // not replace the cursor after a retry, stop or new selection.
        for (let attempt = 0; attempt < 2; attempt++) {
            if (generation !== this.#generation) return false
            let live = true
            let timer
            let cancel
            const isCurrent = () => live && generation === this.#generation
            const cancelled = new Promise(resolve => {
                cancel = () => { live = false; resolve(false) }
            })
            this.#pendingReads.add(cancel)
            const timeout = new Promise((_, reject) => {
                timer = setTimeout(() => {
                    live = false
                    reject(new SpeechChapterTimeout())
                }, this.chapterTimeoutMs)
            })
            try {
                return await Promise.race([
                    Promise.resolve().then(() => isCurrent()
                        ? view.loadTTSSection(index, isCurrent) : false),
                    cancelled,
                    timeout,
                ])
            } catch (error) {
                if (generation !== this.#generation) return false
                // Do not retry the same permanently pending cached extraction.
                if (error instanceof SpeechChapterTimeout) view.discardTTSSection?.(index)
                if (!(error instanceof SpeechChapterTimeout) || attempt === 1) throw error
                console.warn('TTS chapter text loading timed out; retrying the same chapter', index)
            } finally {
                live = false
                clearTimeout(timer)
                this.#pendingReads.delete(cancel)
            }
        }
    }
    async #loadSection(view, index, before, generation) {
        // Speech must not wait for an iframe load/font/layout while the screen
        // is off. Parse the chapter offscreen; presentation follows separately.
        if (view.loadTTSSection && view.book.sections[index]?.createDocument)
            return this.#loadDetachedSection(view, index, generation)
        const deadline = Date.now() + this.navigationTimeoutMs
        while (generation === this.#generation) {
            await view.renderer.goTo({ index })
            if (generation !== this.#generation) return false
            const after = view.renderer.getContents()[0]
            if (after?.index === index && after.doc && after.doc !== before.doc) return true
            // Paginator.goTo intentionally ignores navigation during a page
            // turn. Wait and retry the SAME chapter instead of pausing speech
            // or skipping its heading. A different destination is not ours.
            if (after?.index !== before.index || Date.now() >= deadline)
                throw new Error('TTS chapter navigation did not finish; retry from the current sentence')
            await new Promise(resolve => setTimeout(resolve, this.retryDelayMs))
        }
        return false
    }
    move(direction, { section = false, paragraph = false, last = direction < 0, start = false, range, cfi, preserveReadingPosition = false } = {}) {
        const generation = this.#generation
        const operation = async () => {
            if (generation !== this.#generation) return ''
            const view = this.getView()
            // Reading ahead in a continuous viewport must not reset speech to
            // the new visible chapter. Only an explicit start/section change
            // rebinds the TTS document; its CFI closure owns a stable index.
            if (cfi) {
                const resolved = await view.resolveNavigation(cfi)
                if (generation !== this.#generation) return ''
                if (!resolved?.anchor || !view.book.sections[resolved.index])
                    throw new Error('Cannot locate the selected reading position')
                const content = view.renderer.getContents().find(c => c.index === resolved.index)
                if (content?.doc) view.initTTS(false, { force: true, content })
                else if (!await this.#loadDetachedSection(view, resolved.index, generation)) return ''
                if (generation !== this.#generation) return ''
                range = resolved.anchor(view.tts.doc)
                if (!range) throw new Error('Cannot resolve the selected reading range')
            } else if (start || !view.tts) view.initTTS(false, { force: start })
            if (start) {
                let text
                // Restoring a paused cursor must not move the independently saved page.
                view.ttsRestoring = preserveReadingPosition
                try {
                    text = range ? view.tts.from(range, { exactStart: true }) : view.tts.start()
                    if (text?.then) text = await this.#waitForTranslation(text, generation)
                } finally {
                    view.ttsRestoring = false
                }
                if (text?.trim()) return text
            } else if (!section) {
                let text = paragraph ? view.tts.moveParagraph(direction)
                    : direction > 0 ? view.tts.next(true) : view.tts.prev(true)
                if (text?.then) text = await this.#waitForTranslation(text, generation)
                if (text?.trim()) return text
            }
            const sections = view.book.sections
            for (let attempts = 0; attempts < sections.length; attempts++) {
                if (generation !== this.#generation) return ''
                const before = Number.isInteger(view.tts?.sectionIndex)
                    ? { index: view.tts.sectionIndex, doc: view.tts.doc }
                    : view.renderer.getContents()[0]
                let index = before.index + direction
                while (index >= 0 && index < sections.length && sections[index].linear === 'no') index += direction
                if (index < 0 || index >= sections.length) {
                    view.renderer.pinTtsSection?.(null)
                    return ''
                }
                if (!await this.#loadSection(view, index, before, generation)) return ''
                if (view.tts?.sectionIndex !== index) view.initTTS(false, { force: true })
                let text = last ? view.tts.end({ paragraph }) : view.tts.start()
                if (text?.then) text = await this.#waitForTranslation(text, generation)
                if (text?.trim()) return text
            }
            return ''
        }
        const result = this.#tail.then(operation)
        this.#tail = result.catch(() => {})
        return result
    }
}
