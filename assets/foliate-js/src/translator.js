// Translation modes
export const TranslationMode = {
  OFF: 'off',
  TRANSLATION_ONLY: 'translation-only', 
  ORIGINAL_ONLY: 'original-only',
  BILINGUAL: 'bilingual',
  PARALLEL: 'parallel'
}

// Make TranslationMode globally available for debugging
if (typeof window !== 'undefined') {
  window.TranslationMode = TranslationMode
}

// Translation function that calls Flutter's translation service
const translate = async (text, sessionId, prefetchPages) => {
  try {
    // Call Flutter's translation handler
    return await window.flutter_inappwebview.callHandler('translateText', text, sessionId, prefetchPages)
  } catch (error) {
    if (!prefetchPages) console.error('Translation failed:', error)
    return null
  }
}

const PREFETCH_CACHE_ENTRIES = 512
const PREFETCH_CACHE_CHARACTERS = 512 * 1024

export class Translator {
  #translationMode = TranslationMode.OFF
  observedElements = new Set()
  #translatedElements = new WeakMap()
  #observer = null
  #generation = 0
  #targetLanguage
  #sessionId = null
  #queue = []
  #prefetchQueue = []
  #prefetchActive = null
  #prefetched = new Map()
  #pending = new Set()
  #translating = new Map()
  #running = false
  #destroyed = false
  #textStyle = null
  #fontLoads = new WeakMap()

  setTextStyle(style) {
    this.#pruneDocuments()
    this.#textStyle = style
    for (const element of this.observedElements) {
      const wrapper = element.querySelector('.translated-text')
      if (wrapper) this.#styleTranslation(wrapper)
    }
    this.#refreshLayout(this.observedElements)
  }

  #styleTranslation(wrapper) {
    const style = this.#textStyle
    for (const key of ['font-family', 'font-size', 'font-weight', 'font-style', 'line-height', 'color'])
      wrapper.style.removeProperty(key)
    if (!style) return
    if (/^#[0-9a-f]{6}$/i.test(style.color))
      wrapper.style.setProperty('color', style.color, 'important')
    if (style.font) wrapper.style.setProperty('font-family', style.font, 'important')
    if (style.size >= 8 && style.size <= 48) {
      wrapper.style.setProperty('font-size', `${style.size}px`, 'important')
      wrapper.style.setProperty('line-height', '1.6', 'important')
    }
    wrapper.style.setProperty('font-weight', style.bold ? '700' : '400', 'important')
    wrapper.style.setProperty('font-style', style.italic ? 'italic' : 'normal', 'important')
    const doc = wrapper.ownerDocument
    if (style.fontUrl && doc.defaultView?.FontFace && doc.fonts &&
        this.#fontLoads.get(doc) !== style.fontUrl) {
      this.#fontLoads.set(doc, style.fontUrl)
      for (const old of doc.fonts) if (old.family === style.font) doc.fonts.delete(old)
      const face = new doc.defaultView.FontFace(style.font, `url(${JSON.stringify(style.fontUrl)})`)
      doc.fonts.add(face)
      face.load().then(() => {
        if (!this.#destroyed && this.#textStyle?.fontUrl === style.fontUrl) this.#refreshLayout(this.observedElements)
      }).catch(() => { this.#fontLoads.delete(doc) })
    }
  }
  
  constructor() {
    this.#initializeObserver()
  }

  #initializeObserver() {
    this.#observer = new IntersectionObserver(
      (entries) => {
        // console.log(`IntersectionObserver triggered with ${entries.length} entries`)
        entries.forEach(entry => {
          if (entry.isIntersecting) {
            // console.log('Element intersecting, translating:', entry.target.tagName, entry.target.textContent?.substring(0, 30))
            this.#enqueue(entry.target)
          }
        })
      },
      {
        rootMargin: '0px',
        threshold: 0
      }
    )
  }

  setTranslationMode(mode, sessionId, targetLanguage, refreshLayout = true) {
    if (this.#destroyed) return
    this.#pruneDocuments()
    if (!Object.values(TranslationMode).includes(mode)) {
      console.warn(`Invalid translation mode: ${mode}`)
      return
    }
    
    const oldMode = this.#translationMode
    this.#translationMode = mode
    this.#sessionId = sessionId
    this.#targetLanguage = targetLanguage
    if (mode === TranslationMode.OFF) {
      this.#generation++
      this.#queue = []
      this.#prefetchQueue = []
      this.#pending.clear()
    }
    
    if (oldMode !== mode) {
      // console.log(`Translation mode changed from ${oldMode} to ${mode}`)
      
      if (mode === TranslationMode.OFF) {
        // Turn off translation
        this.#updateTranslationDisplay(refreshLayout)
      } else if (oldMode === TranslationMode.OFF) {
        // Turn on translation - force translate visible elements and wait for completion
        this.#updateTranslationDisplay(refreshLayout)
        this.#forceTranslateVisibleElements()
      } else {
        // Just update display mode
        this.#updateTranslationDisplay(refreshLayout)
        // Shorter translations can reveal paragraphs without a new observer entry.
        this.#forceTranslateVisibleElements()
      }
    }

    // Re-render annotations after translation mode change (and after translation completion)
    if (window.reader && window.reader.annotationsByValue) {
      const existingAnnotations = Array.from(window.reader.annotationsByValue.values())
      if (existingAnnotations.length > 0) {
        // console.log('Re-rendering annotations after translation mode change:', existingAnnotations.length)
        window.renderAnnotations(existingAnnotations)
      }
    }
  }

  getTranslationMode() {
    return this.#translationMode
  }

  observeVisibleRange(range) {
    if (!range || this.#destroyed || this.#translationMode === TranslationMode.OFF) return
    const doc = range.startContainer.ownerDocument
    // Recheck after pagination moves a queued paragraph between columns.
    for (const element of this.observedElements) {
      if (element.ownerDocument === doc && range.intersectsNode(element)) this.#enqueue(element)
    }
  }

  clearPrefetchQueue() {
    this.#prefetchQueue = []
  }

  addPrefetchRange(range, pages = 0) {
    if (!range || !Number.isInteger(pages) || pages < 1 || pages > 5 ||
        this.#destroyed || this.#translationMode === TranslationMode.OFF ||
        window.document.hidden) return
    const doc = range.startContainer.ownerDocument
    const owner = doc?.defaultView
    if (!owner) return
    // Prepared chapter frames may be destroyed immediately after this callback.
    for (const element of this.#walkTextNodes(doc.body || doc.documentElement)) {
      if (!element.isConnected || this.#pending.has(element) ||
          this.#translatedElements.has(element) || !range.intersectsNode(element) ||
          element.closest('.translated-text, .translation-source-hidden, [hidden]') ||
          element.querySelector('.translated-text') || owner.getComputedStyle(element).display === 'none' ||
          owner.getComputedStyle(element).visibility !== 'visible' ||
          !Array.from(element.getClientRects()).some(rect => rect.width > 0 && rect.height > 0)) continue
      const text = element.innerText?.trim()
      if (!text || this.#prefetched.has(text) ||
          this.#prefetchQueue.some(job => job.text === text) ||
          (this.#prefetchActive?.generation === this.#generation &&
           this.#prefetchActive?.sessionId === this.#sessionId &&
           this.#prefetchActive.text === text)) continue
      this.#prefetchQueue.push({text, generation: this.#generation,
        sessionId: this.#sessionId, prefetchPages: pages})
    }
    void this.#drain()
  }

  observeDocument(doc) {
    this.#pruneDocuments()
    // console.log('Observing document for translation, doc:', doc)
    if (!doc || this.#destroyed) {
      console.warn('No document provided to observeDocument')
      return
    }
        
    const textElements = this.#walkTextNodes(doc.body || doc.documentElement)
    // console.log(`Found ${textElements.length} text elements to observe`)
    
    textElements.forEach(element => {
      if (!this.observedElements.has(element)) {
        if (this.#translationMode === TranslationMode.PARALLEL) this.#wrapParallelSource(element)
        this.#observer.observe(element)
        this.observedElements.add(element)
        // console.log('Added element to observer:', element.tagName, element.textContent?.substring(0, 50))
      }
    })
    
    // console.log(`Total observed elements: ${this.observedElements.size}`)
  }

  clearTranslations() {
    this.#pruneDocuments()
    this.#generation++
    this.#queue = []
    this.#prefetchQueue = []
    this.#prefetched.clear()
    this.#pending.clear()
    const previousElements = Array.from(this.observedElements)

    // Remove all translation elements and restore original content
    this.observedElements.forEach(element => {
      const translationElements = element.querySelectorAll('.translated-text')
      translationElements.forEach(trans => trans.remove())
      
      // Restore original text if hidden
      this.#restoreOriginalText(element)
    })
    this.#refreshLayout(previousElements)
    
    // Clear observer
    this.#observer.disconnect()
    this.observedElements.clear()
    this.#translatedElements = new WeakMap()
    
    // Reinitialize observer

    // Keep observing the current chapter so a target-language or provider
    // change can immediately retranslate without waiting for navigation.
    previousElements.forEach(element => {
      if (!this.#destroyed && element?.isConnected) {
        this.#observer.observe(element)
        this.observedElements.add(element)
      }
    })
  }

  #walkTextNodes(root, rejectTags = ['pre', 'code', 'math', 'style', 'script']) {
    const elements = []
    
    const walk = (node, depth = 0) => {
      if (depth > 15) return
      
      const children = Array.from(node.children || [])
      for (const child of children) {
        if (rejectTags.includes(child.tagName.toLowerCase())) {
          continue
        }
        
        // Skip translation elements
        if (child.classList.contains('translated-text')) {
          continue
        }
        
        const hasDirectText = Array.from(child.childNodes).some(node => {
          if (node.__moduTranslationSource === true || node.__moduPageRun === true) return true
          if (node.nodeType === Node.TEXT_NODE && node.textContent?.trim()) {
            return true
          }
          if (node.nodeType === Node.ELEMENT_NODE && node.localName === 'span') {
            return true
          }
          return false
        })
        
        // EPUB prose may consist entirely of inline links or emphasis.
        // Keep the paragraph as the unit for both translation and column layout.
        const inlineParagraph = !hasDirectText && child.matches('p, h1, h2, h3, h4, h5, h6, dt, dd, blockquote, div') &&
          child.children.length > 0 &&
          Array.from(child.children).every(el => el.matches('a, em, strong, b, i, u, small, cite, q, font, mark, sub, sup, br, span')) &&
          child.textContent?.trim()
        if (child.children.length === 0 && child.textContent?.trim()) {
          elements.push(child)
        } else if ((hasDirectText || inlineParagraph) && !child.querySelector(
          'p,div,section,article,blockquote,ul,ol,table,h1,h2,h3,h4,h5,h6')) {
          elements.push(child)
        } else if (child.children.length > 0) {
          walk(child, depth + 1)
        }
      }
    }
    
    walk(root)
    return elements
  }

  #pruneDocuments() {
    // Detached chapter documents can retain connected nodes but lose their window.
    for (const element of this.observedElements) {
      const owner = element.ownerDocument?.defaultView
      if (element.isConnected && owner &&
          (owner === window || owner.frameElement?.isConnected)) continue
      this.#observer.unobserve(element)
      this.observedElements.delete(element)
      this.#pending.delete(element)
      this.#translatedElements.delete(element)
    }
    this.#queue = this.#queue.filter(job => this.observedElements.has(job.element))
  }

  #isVisible(element) {
    if (!element.isConnected || !element.ownerDocument?.defaultView) return false
    let {top, bottom, left, right} = element.getBoundingClientRect()
    let owner = element.ownerDocument.defaultView
    // Chapter rectangles are iframe-local, not reader-window coordinates.
    while (owner && owner !== window) {
      const frame = owner.frameElement
      if (!frame?.isConnected) return false
      const rect = frame.getBoundingClientRect()
      const sx = frame.offsetWidth ? rect.width / frame.offsetWidth : 1
      const sy = frame.offsetHeight ? rect.height / frame.offsetHeight : 1
      top = rect.top + (top + frame.clientTop) * sy
      bottom = rect.top + (bottom + frame.clientTop) * sy
      left = rect.left + (left + frame.clientLeft) * sx
      right = rect.left + (right + frame.clientLeft) * sx
      owner = frame.ownerDocument.defaultView
    }
    return top < window.innerHeight && bottom > 0 &&
      left < window.innerWidth && right > 0
  }

  #enqueue(element) {
    if (this.#destroyed || this.#translationMode === TranslationMode.OFF ||
        this.#translatedElements.has(element) || this.#pending.has(element) ||
        !this.#isVisible(element)) return
    this.#pending.add(element)
    this.#queue.push({element, generation: this.#generation, sessionId: this.#sessionId})
    void this.#drain()
  }

  async #drain() {
    if (this.#running) return
    this.#running = true
    try {
      while (this.#queue.length && !this.#destroyed) {
        const job = this.#queue.shift()
        try {
          if (job.generation === this.#generation && this.#isVisible(job.element)) {
            await this.#translateElement(job.element, job.generation, job.sessionId)
          }
        } finally {
          if (job.generation === this.#generation) {
            this.#pending.delete(job.element)
          }
        }
      }
    } finally { this.#running = false }
    void this.#prefetchNext()
  }

  async #prefetchNext() {
    if (this.#prefetchActive || this.#running || this.#destroyed) return
    while (this.#prefetchQueue.length) {
      const ahead = this.#prefetchQueue.shift()
      if (ahead.generation !== this.#generation || ahead.sessionId !== this.#sessionId ||
          this.#translationMode === TranslationMode.OFF || window.document.hidden ||
          this.#prefetched.has(ahead.text)) continue
      this.#prefetchActive = ahead
      try {
        ahead.result = translate(ahead.text, ahead.sessionId, ahead.prefetchPages)
        const result = await ahead.result
        if (!this.#destroyed && ahead.generation === this.#generation &&
            ahead.sessionId === this.#sessionId && this.#translationMode !== TranslationMode.OFF &&
            !window.document.hidden && typeof result === 'string' && result.trim()) {
          this.#cachePrefetched(ahead.text, result)
        }
      } finally { this.#prefetchActive = null }
      if (this.#running || this.#destroyed) return
    }
  }

  #cachePrefetched(text, translated) {
    if (text.length + translated.length > PREFETCH_CACHE_CHARACTERS) return
    this.#prefetched.delete(text)
    this.#prefetched.set(text, translated)
    let characters = 0
    for (const [source, result] of this.#prefetched) characters += source.length + result.length
    while (this.#prefetched.size > PREFETCH_CACHE_ENTRIES || characters > PREFETCH_CACHE_CHARACTERS) {
      const source = this.#prefetched.keys().next().value
      characters -= source.length + this.#prefetched.get(source).length
      this.#prefetched.delete(source)
    }
  }

  speechSource(doc) {
    if (this.#translationMode !== TranslationMode.TRANSLATION_ONLY) return null
    const generation = this.#generation, session = this.#sessionId
    const active = () => generation === this.#generation && session === this.#sessionId &&
      this.#translationMode === TranslationMode.TRANSLATION_ONLY && !this.#destroyed
    return {
      elements: this.#walkTextNodes(doc.body).filter(el => el.textContent.trim()),
      active,
      output: async element => {
        if (!active()) throw new Error('Translation session changed')
        await this.#translateElement(element, generation, session, true)
        const wrapper = this.#translatedElements.get(element)?.wrapper
        if (!active() || !wrapper) throw new Error('Speech translation unavailable')
        return wrapper
      }
    }
  }

  #request(text, generation, sessionId) {
    const job = this.#translating.get(text)
    if (job?.generation === generation && job.sessionId === sessionId) return job.result
    const result = translate(text, sessionId, 0).finally(() => {
      if (this.#translating.get(text)?.result === result) this.#translating.delete(text)
    })
    this.#translating.set(text, { generation, sessionId, result })
    return result
  }

  async #translateElement(element, generation, sessionId, speech = false) {
    if (this.#translationMode === TranslationMode.OFF) return
    if (this.#translatedElements.has(element)) return
    
    const text = (element.innerText ?? element.textContent)?.trim()
    if (!text) return
    
    try {
      let translatedText = this.#prefetched.get(text)
      const active = this.#prefetchActive
      if (!translatedText && active?.text === text && active.generation === generation &&
          active.sessionId === sessionId) translatedText = await active.result
      if (typeof translatedText !== 'string' || !translatedText.trim()) {
        if (generation !== this.#generation || this.#destroyed) return
        this.#prefetchQueue = this.#prefetchQueue.filter(job => job.text !== text)
        translatedText = await this.#request(text, generation, sessionId)
      }
      if (this.#destroyed || generation !== this.#generation ||
          this.#translationMode === TranslationMode.OFF || !element.isConnected ||
          this.#translatedElements.has(element) ||
          (speech ? sessionId !== this.#sessionId || this.#translationMode !== TranslationMode.TRANSLATION_ONLY
            : !element.ownerDocument?.defaultView || !this.observedElements.has(element)) ||
          typeof translatedText !== 'string' || !translatedText.trim()) return

      // The visible frame may be created after speech has read a detached chapter.
      if (this.#translationMode === TranslationMode.TRANSLATION_ONLY) this.#cachePrefetched(text, translatedText)
      this.#translatedElements.set(element, {
        originalText: text,
        translatedText: translatedText
      })
      
      this.#applyTranslation(element, translatedText)
    } catch (error) {
      console.warn('Translation failed:', error)
    }
  }

  #applyTranslation(element, translatedText) {
    // Remove existing translation if any
    const existingTranslation = element.querySelector('.translated-text')
    if (existingTranslation) {
      existingTranslation.remove()
    }
    
    // Create translation wrapper
    const wrapper = element.ownerDocument.createElementNS('http://www.w3.org/1999/xhtml', 'span')
    wrapper.className = 'translated-text'
    wrapper.__moduTranslationOutput = true
    this.#translatedElements.get(element).wrapper = wrapper
    if (this.#targetLanguage && this.#targetLanguage !== 'auto') wrapper.lang = this.#targetLanguage
    wrapper.setAttribute('data-translation-mark', '1')
    wrapper.style.display = 'block'
    // wrapper.style.fontSize = '0.9em'
    // wrapper.style.color = '#666'
    // wrapper.style.fontStyle = 'italic'
    wrapper.style.marginTop = '0.2em'
    wrapper.textContent = translatedText
    this.#styleTranslation(wrapper)
    
    // Apply based on current mode
    this.#updateElementDisplay(element, wrapper)
    
    element.appendChild(wrapper)
    this.#refreshLayout([element])
  }

  #refreshLayout(elements) {
    const docs = new Set(Array.from(elements, element => element.ownerDocument))
    for (const doc of docs) {
      const owner = doc?.defaultView
      if (owner && (owner === window || owner.frameElement?.isConnected))
        doc.dispatchEvent(new owner.CustomEvent('modu-translation-layout'))
    }
  }

  #updateElementDisplay(element, translationWrapper) {
    const data = this.#translatedElements.get(element)
    if (!data) return
    
    switch (this.#translationMode) {
      case TranslationMode.TRANSLATION_ONLY:
        this.#hideOriginalText(element)
        translationWrapper.style.display = 'block'
        break
        
      case TranslationMode.ORIGINAL_ONLY:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'none'
        break
        
      case TranslationMode.BILINGUAL:
      case TranslationMode.PARALLEL:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'block'
        break
        
      case TranslationMode.OFF:
      default:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'none'
        break
    }
  }

  #hideOriginalText(element) {
    // Use CSS to hide original content instead of removing DOM nodes
    if (!element.hasAttribute('data-original-visibility')) {
      element.setAttribute('data-original-visibility', 'hidden')
      
      // Hide all child nodes except translation elements using CSS
      Array.from(element.childNodes).forEach(node => {
        if (node.nodeType === Node.ELEMENT_NODE) {
          const el = node
          if (!el.classList || !el.classList.contains('translated-text')) {
            // Store and hide using CSS
            if (!el.hasAttribute('data-original-display')) {
              el.setAttribute('data-original-display', el.style.display || 'initial')
              el.style.display = 'none'
            }
          }
        } else if (node.nodeType === Node.TEXT_NODE) {
          // For text nodes, store content and make invisible
          if (!node.__originalContent) {
            node.__originalContent = node.textContent
            node.textContent = ''
          }
        }
      })
    }
    
    // Mark element as having hidden text
    element.classList.add('translation-source-hidden')
  }

  #restoreOriginalText(element) {
    // Restore visibility by reversing the hide operations
    if (element.hasAttribute('data-original-visibility')) {
      // Restore all child nodes
      Array.from(element.childNodes).forEach(node => {
        if (node.nodeType === Node.ELEMENT_NODE) {
          const el = node
          if (!el.classList || !el.classList.contains('translated-text')) {
            // Restore original display
            if (el.hasAttribute('data-original-display')) {
              const originalDisplay = el.getAttribute('data-original-display')
              el.style.display = originalDisplay === 'initial' ? '' : originalDisplay
              el.removeAttribute('data-original-display')
            }
          }
        } else if (node.nodeType === Node.TEXT_NODE) {
          // Restore text content
          if (node.__originalContent !== undefined) {
            node.textContent = node.__originalContent
            delete node.__originalContent
          }
        }
      })
      
      element.removeAttribute('data-original-visibility')
    }
    
    element.classList.remove('translation-source-hidden')
  }

  #forceTranslateVisibleElements() {
    this.observedElements.forEach(element => this.#enqueue(element))
  }

  #wrapParallelSource(element) {
    if (element.hasAttribute('data-modu-translation-pair') ||
        !element.matches('p, div, blockquote, dt, dd, h1, h2, h3, h4, h5, h6') ||
        element.closest('table, figure, svg, math') ||
        element.querySelector('img, svg, video, audio, iframe, ruby, math')) return
    const source = element.ownerDocument.createElementNS('http://www.w3.org/1999/xhtml', 'modu-translation-source')
    source.__moduTranslationSource = true
    source.setAttribute('dir', 'auto')
    for (const node of Array.from(element.childNodes)) {
      if (node.__moduTranslationOutput !== true) source.appendChild(node)
    }
    element.insertBefore(source, element.firstChild)
    element.setAttribute('data-modu-translation-pair', '')
  }

  #unwrapParallelSource(element) {
    const source = element.firstChild
    if (source?.__moduTranslationSource !== true) return
    while (source.firstChild) element.insertBefore(source.firstChild, source)
    source.remove()
    element.removeAttribute('data-modu-translation-pair')
  }

  #updateTranslationDisplay(refreshLayout) {
    this.observedElements.forEach(element => {
      const translationWrapper = element.querySelector('.translated-text')
      if (this.#translationMode !== TranslationMode.PARALLEL) this.#unwrapParallelSource(element)
      if (translationWrapper) this.#updateElementDisplay(element, translationWrapper)
      if (this.#translationMode === TranslationMode.PARALLEL) this.#wrapParallelSource(element)
    })
    if (refreshLayout) this.#refreshLayout(this.observedElements)
  }

  destroy() {
    // A popup closed during renderer import may be disposed again afterwards.
    if (this.#destroyed) return
    this.#destroyed = true
    this.#translationMode = TranslationMode.OFF
    for (const element of this.observedElements) this.#unwrapParallelSource(element)
    this.clearTranslations()
    this.#observer = null
  }
}
