const blockTags = new Set([
    'article', 'aside', 'audio', 'blockquote', 'caption',
    'details', 'dialog', 'div', 'dl', 'dt', 'dd',
    'figure', 'footer', 'form', 'figcaption',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hgroup', 'hr', 'li',
    'main', 'math', 'nav', 'ol', 'p', 'pre', 'section', 'tr',
])

function rangeIsEmpty(range, shouldSkipTextNode) {
    // Separators have no speech. Exclude them from the cursor in BOTH
    // directions, otherwise Previous lands on one and playback skips forward.
    return range.collapsed || /^[\p{P}\p{Z}\p{Cc}\p{Cf}\s⋯]*$/u.test(getRangeText(range, shouldSkipTextNode))
}

const quoteChars = new Set(['"', "'", '“', '”', '‘', '’'])

const noteTypes = new Set(['noteref', 'backlink', 'pagebreak', 'footnote',
    'footnotes', 'endnote', 'endnotes', 'rearnote', 'rearnotes', 'note'])
const typesOf = el => (el.getAttributeNS?.('http://www.idpf.org/2007/ops', 'type')
    ?? el.getAttribute('epub:type') ?? '').split(/\s+/)
const explicitNote = el => typesOf(el).some(type => noteTypes.has(type))
    || (el.getAttribute('role') ?? '').split(/\s+/)
        .some(role => noteTypes.has(role.replace(/^doc-/, '')))
    || [...el.classList].some(name => /^(?:footnotes?|fnotes?|endnotes?|rearnotes?|noteref|footnote-ref|footnote-backref)(?:[-_]\d+)?$/i.test(name))

const isNoteReference = el => typesOf(el).includes('noteref')
    || (el.getAttribute('role') ?? '').split(/\s+/).includes('doc-noteref')
    || [...el.classList].some(name => /^(?:noteref|footnote-ref)(?:[-_]\d+)?$/i.test(name))
const isNoteMarker = el => /^(?:\d+|\[\d+\]|\(\d+\)|（\d+）|[①-⑳*†‡]+|注\d*)$/.test(el.textContent.trim())
const localLinkTarget = (doc, link) => {
    const href = link.getAttribute('href') ?? ''
    if (!href.startsWith('#')) return null
    try { return doc.getElementById(decodeURIComponent(href.slice(1))) }
    catch (_) { return null }
}
const isNoteBacklink = (doc, link, target) => {
    if (typesOf(link).includes('backlink')
        || (link.getAttribute('role') ?? '').split(/\s+/).includes('doc-backlink')
        || link.classList.contains('footnote-backref')) return true
    if (!target) return false
    if (isNoteReference(target)) return true
    // Older EPUBs have untyped reciprocal links: superscript note6 ->
    // footnote6, then footnote6 -> note6. The latter points to BODY text.
    // Determine direction before excluding a target's entire paragraph.
    // Require a reciprocal numbered pair, not just a note-like target name.
    if (localLinkTarget(doc, target) !== link || !isNoteMarker(target)) return false
    if (target.closest('sup') && !link.closest('sup')) return true
    return /^(?:footnote|endnote|rearnote|fn)[-_.]?\d+$/i.test(link.id)
        && /^(?:note|noteref|fnref|ref)[-_.]?\d+$/i.test(target.id)
}

const createTextFilter = doc => {
    const excluded = new WeakSet()
    // Legacy books often use an ordinary numbered link instead of epub:type.
    // Require note-specific evidence; TOC links and ordinary superscripts stay.
    for (const link of doc.querySelectorAll('a[href]')) {
        const href = link.getAttribute('href')
        const target = localLinkTarget(doc, link)
        if (isNoteBacklink(doc, link, target)) {
            excluded.add(link)
            continue // Its target is BODY text, not a note to suppress.
        }
        const marker = isNoteMarker(link)
        const noteTarget = /(?:^|[/#])(?:footnotes?|endnotes?|rearnotes?|notes?|fn)[-_.\d]/i.test(href)
        const knownTarget = target && explicitNote(target)
            && !isNoteReference(target)
        // Publisher notes use ch5-back -> other.xhtml#ch5 without EPUB roles.
        // Require the paired ID and superscript, not just a numeric link.
        const pairedReference = /\d-back$/.test(link.id)
            && /^[^:#?]*#[^#]+$/.test(href) && !href.startsWith('//')
            && href.endsWith(`#${link.id.slice(0, -5)}`)
            && (link.closest('sup') || link.querySelector('sup'))
        if (!explicitNote(link) && !knownTarget && !(marker && (noteTarget || pairedReference))) continue
        excluded.add(link)
        if (target) {
            // A backlink anchor at the start of a note usually owns no text;
            // exclude its paragraph/list item, not the surrounding chapter.
            const block = target.matches('a,span,sup')
                ? target.closest('p,li,aside') : target
            if (block && block !== doc.body) excluded.add(block)
        }
    }
    const cache = new WeakMap()
    const skipElement = el => {
        if (!el) return false
        if (cache.has(el)) return cache.get(el)
        const isRoot = el === doc.body || el === doc.documentElement
        const ownHidden = !isRoot && (el.hidden || el.getAttribute('aria-hidden') === 'true'
            || el.style?.display === 'none' || el.style?.visibility === 'hidden'
            || doc.defaultView?.getComputedStyle(el).display === 'none')
        const skip = excluded.has(el) || explicitNote(el) || ownHidden
            || ['script', 'style', 'template', 'rt', 'rp'].includes(el.localName)
            || skipElement(el.parentElement)
        cache.set(el, skip)
        return skip
    }
    return node => skipElement(node.parentElement)
}

const getRangeText = (range, shouldSkipTextNode) => {
    // Read the ORIGINAL nodes: cloneContents() loses the ancestor's note/hidden
    // attributes when both boundaries fall inside it, and loses computed CSS.
    const doc = range.startContainer.ownerDocument
    const root = range.commonAncestorContainer
    const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    let text = ''
    for (let node = root.nodeType === 3 ? root : walker.nextNode(); node; node = walker.nextNode()) {
        if (!range.intersectsNode(node) || shouldSkipTextNode(node)) continue
        const start = node === range.startContainer ? range.startOffset : 0
        const end = node === range.endContainer ? range.endOffset : node.length
        text += node.textContent.slice(start, end)
    }
    return text
}

const findBlockAncestor = node => {
    let el = node.parentElement
    while (el && !blockTags.has(el.tagName?.toLowerCase?.())) {
        el = el.parentElement
    }
    return el ?? node.ownerDocument?.body ?? null
}

const isSentenceTerminator = (char, nextChar) => {
    if (char === '.') {
        if (!nextChar) return true
        if (quoteChars.has(nextChar)) return true
        if (/\s/.test(nextChar)) return true
        return false
    }
    return char === '!' || char === '?' || char === '。' || char === '！' || char === '？'
}

const advancePastQuotes = (text, index) => {
    let end = index
    while (end < text.length && quoteChars.has(text[end])) end++
    return end
}

function* getBlocks(doc, shouldSkipTextNode, root) {
    const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    let startNode = null
    let startOffset = 0
    let currentBlock = null
    let lastNode = null
    let lastOffset = 0

    const flushRange = () => {
        if (!startNode || !lastNode) return null
        const range = doc.createRange()
        range.setStart(startNode, startOffset)
        range.setEnd(lastNode, lastOffset)
        startNode = null
        startOffset = 0
        currentBlock = null
        lastNode = null
        lastOffset = 0
        if (rangeIsEmpty(range, shouldSkipTextNode)) return null
        return range
    }

    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (!node.textContent) continue
        if (shouldSkipTextNode(node)) continue

        const block = findBlockAncestor(node)

        if (!startNode) {
            startNode = node
            startOffset = 0
            currentBlock = block
        } else if (block !== currentBlock) {
            const range = flushRange()
            if (range) yield range
            startNode = node
            startOffset = 0
            currentBlock = block
        }

        const text = node.textContent
        let index = 0
        while (index < text.length) {
            const char = text[index]
            const nextChar = text[index + 1]
            if (isSentenceTerminator(char, nextChar)) {
                const endOffset = advancePastQuotes(text, index + 1)
                const range = doc.createRange()
                range.setStart(startNode, startOffset)
                range.setEnd(node, endOffset)
                if (!rangeIsEmpty(range, shouldSkipTextNode)) yield range
                startNode = node
                startOffset = endOffset
                lastNode = node
                lastOffset = endOffset
                index = endOffset
                continue
            }
            index += 1
        }

        lastNode = node
        lastOffset = text.length

        if (startNode === node && startOffset === text.length) {
            startNode = null
            startOffset = 0
            currentBlock = null
        }
    }

    const remaining = flushRange()
    if (remaining) yield remaining
}

// Online services synthesize bounded runs of sentences from ONE DOM paragraph.
// Keep real ranges as the playback units so peeking, highlighting, navigation
// and selected-text starts all use identical boundaries (no guessed timestamps).
const speechGroupCharacters = 240
const speechGroupSentences = 4

function* splitSpeechRange(range, shouldSkipTextNode, maxCharacters) {
    const doc = range.startContainer.ownerDocument
    const root = range.commonAncestorContainer
    const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    const spans = []
    let text = ''
    for (let node = root.nodeType === 3 ? root : walker.nextNode(); node; node = walker.nextNode()) {
        if (!range.intersectsNode(node) || shouldSkipTextNode(node)) continue
        const start = node === range.startContainer ? range.startOffset : 0
        const end = node === range.endContainer ? range.endOffset : node.length
        if (end <= start) continue
        spans.push({ node, start, offset: text.length, length: end - start })
        text += node.textContent.slice(start, end)
    }
    if (text.length <= maxCharacters) { yield range; return }
    const boundary = (offset, end) => {
        const span = spans.find(s => end
            ? offset > s.offset && offset <= s.offset + s.length
            : offset >= s.offset && offset < s.offset + s.length)
        return [span.node, span.start + offset - span.offset]
    }
    for (let start = 0; start < text.length;) {
        let end = Math.min(start + maxCharacters, text.length)
        if (end < text.length) {
            // Prefer a clause/word boundary in the latter half of a long
            // sentence; otherwise split without breaking a surrogate pair.
            for (let i = end - 1; i >= start + maxCharacters / 2; i--) {
                if (/[，,；;：:\s]/u.test(text[i])) { end = i + 1; break }
            }
            if (/[\uDC00-\uDFFF]/.test(text[end]) && /[\uD800-\uDBFF]/.test(text[end - 1])) end--
        }
        const part = doc.createRange()
        part.setStart(...boundary(start, false))
        part.setEnd(...boundary(end, true))
        if (!rangeIsEmpty(part, shouldSkipTextNode)) yield part
        start = end
    }
}

function* getSpeechGroups(blocks, shouldSkipTextNode, maxCharacters, maxSentences) {
    let group = null
    let block = null
    let length = 0
    let count = 0
    for (const sentence of blocks) {
        for (const part of splitSpeechRange(sentence, shouldSkipTextNode, maxCharacters)) {
            const nextBlock = findBlockAncestor(part.startContainer)
            const size = getRangeText(part, shouldSkipTextNode).length
            if (group && (nextBlock !== block || count >= maxSentences
                || length + size > maxCharacters)) {
                yield group
                group = null
            }
            if (!group) {
                group = part.cloneRange()
                block = nextBlock
                length = size
                count = 1
            } else {
                group.setEnd(part.endContainer, part.endOffset)
                length += size
                count++
            }
        }
    }
    if (group) yield group
}

class ListIterator {
    #arr = []
    #iter
    #index = -1
    #f
    constructor(iter, f = x => x) {
        this.#iter = iter
        this.#f = f
    }
    current() {
        if (this.#arr[this.#index]) return this.#f(this.#arr[this.#index])
    }
    first() {
        const newIndex = 0
        if (this.#arr[newIndex]) {
            this.#index = newIndex
            return this.#f(this.#arr[newIndex])
        }
    }
    last() {
        for (const value of this.#iter) this.#arr.push(value)
        const newIndex = this.#arr.length - 1
        if (this.#arr[newIndex]) {
            this.#index = newIndex
            return this.#f(this.#arr[newIndex])
        }
    }
    prev() {
        const newIndex = this.#index - 1
        if (this.#arr[newIndex]) {
            this.#index = newIndex
            return this.#f(this.#arr[newIndex])
        }
    }
    next() {
        const newIndex = this.#index + 1
        if (this.#arr[newIndex]) {
            this.#index = newIndex
            return this.#f(this.#arr[newIndex])
        }
        while (true) {
            const { done, value } = this.#iter.next()
            if (done) break
            this.#arr.push(value)
            if (this.#arr[newIndex]) {
                this.#index = newIndex
                return this.#f(this.#arr[newIndex])
            }
        }
    }
    #ensure(index) {
        while (this.#arr[index] == null) {
            const { done, value } = this.#iter.next()
            if (done) break
            this.#arr.push(value)
            if (this.#arr.length - 1 >= index) break
        }
        return this.#arr[index]
    }
    prepare() {
        const newIndex = this.#index + 1
        if (this.#arr[newIndex]) return this.#f(this.#arr[newIndex])
        while (true) {
            const { done, value } = this.#iter.next()
            if (done) break
            this.#arr.push(value)
            if (this.#arr[newIndex]) return this.#f(this.#arr[newIndex])
        }
    }
    peek(count = 1, offset = 1) {
        if (count <= 0) return []
        const startIndex = Math.max(this.#index + offset, 0)
        const results = []
        const endIndex = startIndex + count
        for (let idx = startIndex; idx < endIndex; idx++) {
            const value = this.#arr[idx] ?? this.#ensure(idx)
            if (!value) break
            results.push(this.#f(value))
        }
        return results
    }
    find(f) {
        const index = this.#arr.findIndex(x => f(x))
        if (index > -1) {
            this.#index = index
            return this.#f(this.#arr[index])
        }
        while (true) {
            const { done, value } = this.#iter.next()
            if (done) break
            this.#arr.push(value)
            if (f(value)) {
                this.#index = this.#arr.length - 1
                return this.#f(value)
            }
        }
    }
}

export class TTS {
    #list
    #lastMark
    #getCfi
    #textFilter
    #partial
    #paragraphEnds = new WeakSet()
    constructor(doc, textWalker, highlight, getCfi,
        { paragraphMode = false, sentenceMode = false, maxCharacters = speechGroupCharacters,
            root = doc.body, filter = createTextFilter(doc) } = {}) {
        this.doc = doc
        this.highlight = highlight
        this.#getCfi = getCfi
        const shouldSkipTextNode = filter
        this.#textFilter = shouldSkipTextNode
        this.paragraphMode = paragraphMode
        const limit = Number.isInteger(maxCharacters) && maxCharacters >= 100 && maxCharacters <= 2000
            ? maxCharacters : speechGroupCharacters
        const blocks = getBlocks(doc, shouldSkipTextNode, root)
        const ranges = paragraphMode ? getSpeechGroups(blocks, shouldSkipTextNode, limit,
            sentenceMode ? 1 : speechGroupSentences)
            : blocks
        const paragraphEnds = this.#paragraphEnds
        function* markEnds() {
            let pending = null
            for (const range of ranges) {
                if (pending) {
                    if (findBlockAncestor(pending.endContainer) !== findBlockAncestor(range.startContainer))
                        paragraphEnds.add(pending)
                    yield pending
                }
                pending = range
            }
            if (pending) { paragraphEnds.add(pending); yield pending }
        }
        this.#list = new ListIterator(paragraphMode ? markEnds() : ranges, range => {
            return [getRangeText(range, shouldSkipTextNode), range]
        })
    }

    #getText(text, getNode) {
        if (!text) return ''
        if (!getNode) return text
        const tempElement = document.createElement('div')
        tempElement.innerHTML = text
        let node = getNode(tempElement)?.previousSibling
        while (node) {
            const next = node.previousSibling ?? node.parentNode?.previousSibling
            node.parentNode.removeChild(node)
            node = next
        }
        return tempElement.textContent
    }

    #ensureCurrentEntry() {
        const current = this.#list.current()
        if (current) return current
        return this.#list.first() ?? this.#list.next()
    }

    #locationOf(range) {
        // CFI is optional presentation metadata, not a prerequisite for speech.
        // Do not let a detached/relaid-out range discard an otherwise valid
        // sentence or abort the whole producer batch.
        try { return this.#getCfi?.(range.cloneRange()) ?? null }
        catch (_) {
            console.warn('TTS location unavailable; retaining speech text')
            return null
        }
    }

    #resultFrom(entry, { highlight = false } = {}) {
        if (!entry) return null
        let [text, range] = entry
        if (range === this.#partial?.original) {
            range = this.#partial.range
            text = getRangeText(range, this.#textFilter)
        }
        if (!text || !range) return null
        const plainText = this.#getText(text)
        let cfi = null
        if (highlight && this.highlight && range.cloneRange) {
            try { cfi = this.highlight(range.cloneRange()) ?? null }
            catch (_) {
                console.warn('TTS presentation unavailable; continuing speech')
            }
        }
        if (!cfi && this.#getCfi && range.cloneRange) {
            cfi = this.#locationOf(range)
        }
        return { text: plainText, cfi,
            ...(this.paragraphMode ? { endsParagraph: this.#paragraphEnds.has(entry[1]) } : {}) }
    }

    start() {
        this.#partial = null
        this.#lastMark = null
        const entry = this.#list.first()
        if (!entry) return this.next(true)
        return this.#resultFrom(entry, { highlight: true })?.text
    }

    end({ paragraph = false } = {}) {
        this.#partial = null
        this.#lastMark = null
        let entry = this.#list.last()
        if (!entry) return this.next()
        if (paragraph) entry = this.#paragraphStart(entry)
        return this.#resultFrom(entry, { highlight: true })?.text
    }

    resume() {
        const entry = this.#list.current()
        if (!entry) return this.next()
        return this.#resultFrom(entry)?.text
    }

    prev(paused) {
        this.#partial = null
        this.#lastMark = null
        const entry = this.#list.prev()
        return this.#resultFrom(entry, { highlight: paused })?.text
    }

    next(paused) {
        this.#partial = null
        this.#lastMark = null
        const entry = this.#list.next()
        return this.#resultFrom(entry, { highlight: paused })?.text
    }

    #paragraphStart(entry) {
        const block = findBlockAncestor(entry[1].startContainer)
        let before
        while ((before = this.#list.prev())) {
            if (findBlockAncestor(before[1].startContainer) !== block) {
                this.#list.next()
                break
            }
            entry = before
        }
        return entry
    }

    moveParagraph(direction) {
        const original = this.#ensureCurrentEntry()
        if (!original) return
        const block = findBlockAncestor(original[1].startContainer)
        let entry
        do {
            entry = direction > 0 ? this.#list.next() : this.#list.prev()
        } while (entry && findBlockAncestor(entry[1].startContainer) === block)
        if (!entry) {
            this.#list.find(range => range === original[1])
            return
        }
        if (direction < 0) entry = this.#paragraphStart(entry)
        this.#partial = null
        this.#lastMark = null
        return this.#resultFrom(entry, { highlight: true })?.text
    }

    // get next text without moving the iterator
    prepare() {
        const entry = this.#list.prepare()
        return this.#resultFrom(entry)?.text
    }

    from(range, { exactStart = false } = {}) {
        this.#lastMark = null
        this.#partial = null
        if (range.startContainer.ownerDocument !== this.doc) return null
        const entry = this.#list.find(range_ =>
            range.compareBoundaryPoints(Range.END_TO_START, range_) <= 0)
        if (exactStart && entry?.[1] && range.compareBoundaryPoints(Range.START_TO_START, entry[1]) > 0) {
            const tail = entry[1].cloneRange()
            tail.setStart(range.startContainer, range.startOffset)
            if (rangeIsEmpty(tail, this.#textFilter)) return this.next(true)
            this.#partial = { original: entry[1], range: tail }
        }
        return this.#resultFrom(entry, { highlight: true })?.text
    }

    currentDetail() {
        const entry = this.#ensureCurrentEntry()
        return this.#resultFrom(entry)
    }

    collectDetails(count = 1, { includeCurrent = false, offset = 1 } = {}) {
        if (!Number.isFinite(count) || count <= 0) return []
        const details = []
        if (includeCurrent) {
            const entry = this.#ensureCurrentEntry()
            const detail = this.#resultFrom(entry)
            if (detail) details.push(detail)
        }
        const needed = count - details.length
        if (needed <= 0) return details
        const entries = this.#list.peek(needed, offset)
        for (const entry of entries) {
            const detail = this.#resultFrom(entry)
            if (detail) details.push(detail)
        }
        return details
    }

    highlightCfi(cfi) {
        if (!cfi) return null
        // Audio presentation may complete late after resume/chapter navigation.
        // It must never seek the speech iterator backwards (or consume ahead).
        const entry = this.#list.current()
        const range = this.#partial && entry?.[1] === this.#partial.original ? this.#partial.range : entry?.[1]
        if (!range || this.#locationOf(range) !== cfi) return null
        return this.#resultFrom(entry, { highlight: true })
    }

    // Presentation-only progress: never advance the speech/prefetch iterator.
    progressRange({ fraction, offset } = {}) {
        const entry = this.#list.current()
        const range = this.#partial && entry?.[1] === this.#partial.original
            ? this.#partial.range : entry?.[1]
        if (!range) return null
        const length = getRangeText(range, this.#textFilter).length
        let remaining = Number.isInteger(offset) ? offset
            : Number.isFinite(fraction) ? Math.floor(length * fraction) : -1
        if (remaining < 0 || !length) return null
        remaining = Math.min(remaining, length - 1)
        const root = range.commonAncestorContainer
        const walker = this.doc.createTreeWalker(root, NodeFilter.SHOW_TEXT)
        for (let node = root.nodeType === 3 ? root : walker.nextNode(); node; node = walker.nextNode()) {
            if (!range.intersectsNode(node) || this.#textFilter(node)) continue
            const start = node === range.startContainer ? range.startOffset : 0
            const end = node === range.endContainer ? range.endOffset : node.length
            if (remaining >= end - start) { remaining -= end - start; continue }
            const result = range.cloneRange()
            let index = start + remaining
            if (index > start && /[\uDC00-\uDFFF]/.test(node.data[index]) &&
                /[\uD800-\uDBFF]/.test(node.data[index - 1])) index--
            result.setStart(node, index)
            return result
        }
        return null
    }
}


// A translation can have different sentence boundaries from its source. Build
// each paragraph's real ranges only after its translated span exists.
export class TranslatedTTS {
    #source
    #create
    #index = -1
    #elements
    #cancelled = false
    #units = new Map()
    #current
    constructor(doc, source, highlight, getCfi, options) {
        this.doc = doc
        this.#source = source
        const filter = createTextFilter(doc)
        this.#elements = source.elements.filter(el => !filter(el.firstChild))
        this.#create = root => new TTS(doc, null, highlight, getCfi, { ...options, root, filter })
    }
    #unit(index) {
        let job = this.#units.get(index)
        if (!job) {
            job = {}
            job.ready = this.#source.output(this.#elements[index]).then(root => {
                job.tts = this.#create(root)
                return job.tts
            })
            this.#units.set(index, job)
        }
        return job
    }
    cancelPending() { this.#cancelled = true }
    async #seek(index, step, range, paragraph = false) {
        for (; this.#elements[index]; index += step) {
            const job = this.#unit(index)
            this.#units.delete(index)
            const unit = await job.ready
            if (this.#cancelled) return
            if (!this.#source.active()) throw new Error('Translation session changed')
            const text = range && this.#elements[index].contains(range.startContainer)
                ? unit.from(range, { exactStart: true })
                : step < 0 ? unit.end({ paragraph }) : unit.start()
            if (!text?.trim()) continue
            this.#index = index
            this.#current = unit
            return text
        }
    }
    start() { return this.#seek(0, 1) }
    end({ paragraph } = {}) { return this.#seek(this.#elements.length - 1, -1, null, paragraph) }
    from(range) {
        const index = this.#elements.findIndex(el => range.comparePoint(el, el.childNodes.length) >= 0)
        return this.#seek(index, 1, range)
    }
    next() { return this.#current?.next(true) ?? this.#seek(this.#index + 1, 1) }
    prev() { return this.#current?.prev(true) ?? this.#seek(this.#index - 1, -1) }
    moveParagraph(step) { return this.#seek(this.#index + step, step, null, true) }
    currentDetail() { return this.#current?.currentDetail() }
    highlightCfi(cfi) { return this.#current?.highlightCfi(cfi) }
    progressRange(options) { return this.#current?.progressRange(options) }
    prepare() { return this.collectDetails(1)[0]?.text }
    collectDetails(count, options = {}) {
        if (this.#cancelled || !this.#current || !this.#source.active()) return []
        const details = this.#current.collectDetails(count, options)
        // The producer polls during playback. Return the ready prefix now and
        // warm only the first missing paragraph without moving the cursor.
        for (let i = this.#index + 1; details.length < count && this.#elements[i]; i++) {
            const unit = this.#unit(i)
            if (!unit.tts) {
                void unit.ready.catch(() => {}) // Navigation surfaces the failure.
                break
            }
            details.push(...unit.tts.collectDetails(count - details.length, { includeCurrent: true }))
        }
        return details
    }
}
