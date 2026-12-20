// A bounded, live DOM window for horizontal reflowable books. Resource loading
// is serialized; inserting an iframe by changing CSS order must not move/reload
// existing iframe nodes. Preparing a chapter is deliberately not activation.
export class ContinuousSectionWindow {
  entries = new Map()
  current = null
  pinned = null
  closed = false
  busy = false
  timer = null
  warming = false
  pending = new Map()
  loadQueue = []
  loading = false
  anchor = null
  textAnchor = null
  scrolling = 0
  constructor({ container, sections, create, activate, changed, alignScroll,
    maxViews = 9, maxBytes = 8 * 1024 * 1024 }) {
    Object.assign(this, { container, sections, create, activate, changed, alignScroll, maxViews, maxBytes })
    container.style.display = 'flex'
    container.style.flexDirection = 'column'
    container.style.overflowAnchor = 'none'
    this.tailSpace = container.ownerDocument.createElement('div')
    Object.assign(this.tailSpace.style, { order: '2147483647', flex: '0 0 auto',
      height: `${container.clientHeight}px`, pointerEvents: 'none' })
    container.append(this.tailSpace)
  }
  adjacent(index, direction) {
    for (let i = index + direction; i >= 0 && i < this.sections.length; i += direction)
      if (this.sections[i]?.load && this.sections[i].linear !== 'no') return i
  }
  get ordered() { return [...this.entries.values()].filter(e => e.ready && !e.detached).sort((a, b) => a.index - b.index) }
  top(entry) {
    return entry.view.element.getBoundingClientRect().top -
      this.container.getBoundingClientRect().top + this.container.scrollTop
  }
  get height() { return this.container.clientHeight }
  remember() {
    this.anchor = this.current?.ready ? { entry: this.current,
      y: this.top(this.current) - this.container.scrollTop, scroll: this.container.scrollTop } : null
  }
  compensate(snapshot = this.anchor) {
    if (!snapshot || !this.entries.has(snapshot.entry.index)) return
    // Writing an unchanged scrollTop can interrupt native momentum on mobile.
    const target = this.top(snapshot.entry) - snapshot.y
    if (Math.abs(target - this.container.scrollTop) > .5) this.container.scrollTop = target
    this.remember()
  }
  drop(entry) {
    entry.view.destroy()
    entry.view.element.remove()
    this.entries.delete(entry.index)
    this.sections[entry.index].unload?.()
  }
  makeRoom(index, foreground) {
    const bytes = () => [...this.entries.values()].reduce((n, e) => n + (this.sections[e.index].size || 0), 0)
    while (this.entries.size >= this.maxViews || (this.entries.size > 0 &&
      bytes() + (this.sections[index].size || 0) > this.maxBytes)) {
      const list = this.ordered
      const candidates = [...this.entries.values()].filter(e => e !== this.current && e !== this.scrollOrigin && e.index !== this.pinned &&
        (e.detached || e === list[0] || e === list.at(-1)) &&
        (foreground || e.detached || (index > list.at(-1)?.index ? e === list[0] : e === list.at(-1))) &&
        (foreground || e.detached || Math.abs(e.index - this.current.index) > Math.abs(index - this.current.index)) &&
        !e.view.document.getSelection()?.toString() && ((foreground && !this.scrolling) ||
          this.top(e) + e.view.element.getBoundingClientRect().height < this.container.scrollTop ||
          this.top(e) > this.container.scrollTop + this.height))
      candidates.sort((a, b) => Math.abs(b.index - index) - Math.abs(a.index - index))
      // Extremely short chapters can fill one viewport with more than nine
      // frames. Retain that visible window, with a fixed pathological-case cap.
      if (!candidates.length) return foreground && (!this.scrolling || this.entries.size < this.maxViews * 4)
      this.remember()
      this.drop(candidates[0])
      this.compensate()
    }
    return true
  }
  ensure(index, foreground = false) {
    if (this.closed) return Promise.resolve()
    if (this.entries.has(index)) {
      const entry = this.entries.get(index)
      const list = this.ordered
      if (entry.detached && list.length &&
        (this.adjacent(list[0].index, -1) === index || this.adjacent(list.at(-1).index, 1) === index)) {
        this.remember()
        entry.detached = false
        entry.view.element.style.display = 'flex'
        this.compensate()
        this.updateTail()
        if (!this.busy) this.changed?.()
      }
      return Promise.resolve(entry)
    }
    const existing = this.pending.get(index)
    if (existing) {
      existing.foreground ||= foreground
      return existing.promise
    }
    if (!this.sections[index]?.load) return Promise.resolve()
    const job = { index, foreground }
    job.promise = new Promise((resolve, reject) => Object.assign(job, { resolve, reject }))
    this.pending.set(index, job)
    this.loadQueue.push(job)
    void this.pumpLoads()
    return job.promise
  }
  finish(job, entry, error) {
    this.pending.delete(job.index)
    if (error) job.reject(error)
    else job.resolve(entry)
  }
  backgroundRelevant(job) {
    if (job.foreground || !this.current) return true
    const list = this.ordered
    return this.adjacent(list[0]?.index, -1) === job.index ||
      this.adjacent(list.at(-1)?.index, 1) === job.index
  }
  async pumpLoads() {
    if (this.loading) return
    this.loading = true
    try {
      while (this.loadQueue.length) {
        const priority = this.loadQueue.findIndex(job => job.foreground)
        const [job] = this.loadQueue.splice(Math.max(0, priority), 1)
        const { index } = job
        if (this.closed || !this.backgroundRelevant(job) ||
          (!job.foreground && this.sections[index].size > 2 * 1024 * 1024) ||
          !this.makeRoom(index, job.foreground)) {
          this.finish(job)
          continue
        }
        try {
          // Only EPUB resource acquisition must be serialized for shared
          // CSS/font reference counts. A hidden iframe's fonts/layout must not
          // hold that queue or block an unrelated foreground chapter.
          const src = await this.sections[index].load()
          void this.prepare(job, src).then(entry => this.finish(job, entry),
            error => this.finish(job, undefined, error))
        } catch (error) { this.finish(job, undefined, error) }
      }
    } finally { this.loading = false }
  }
  async prepare(job, src) {
    const { index } = job
    let view, retained = false
    try {
      // Give pending input/foreground navigation a turn before speculative
      // parsing and layout. Warm-up itself remains one chapter at a time.
      if (!job.foreground) await new Promise(resolve => setTimeout(resolve, 0))
      if (this.closed || !this.backgroundRelevant(job)) return
      view = await this.create(index, src)
      // The user may have jumped elsewhere while fonts/images were loading.
      // Recheck capacity and adjacency before inserting any late document.
      if (this.closed || !this.backgroundRelevant(job) ||
        !this.makeRoom(index, job.foreground)) return
      this.remember()
      const entry = { index, src, view, ready: true, activated: false }
      this.entries.set(index, entry)
      retained = true
      Object.assign(view.element.style, { position: 'relative', order: String(index),
        visibility: '', pointerEvents: '', left: '', top: '', contentVisibility: 'visible' })
      this.compensate()
      this.updateTail()
      if (!this.busy) this.changed?.()
      return entry
    } finally {
      if (!retained) {
        view?.destroy(); view?.element.remove()
        this.sections[index].unload?.()
      }
    }
  }
  select(entry) {
    if (!entry || this.current === entry) return
    if (entry.detached) {
      entry.detached = false
      entry.view.element.style.display = 'flex'
      this.trimTo(entry.index)
    }
    this.current = entry
    this.activate(entry)
    entry.activated = true
    this.remember()
  }
  track(list = this.ordered) {
    if (this.closed || this.busy) return
    const position = this.container.scrollTop + 1
    const entry = list.find(e => this.top(e) + e.view.element.getBoundingClientRect().height > position) ?? list.at(-1)
    this.select(entry)
    // Initialize only documents actually visible, not speculative neighbors.
    // Restore the primary chapter after wiring a visible trailing document.
    for (const e of list) if (!e.activated && this.top(e) < position + this.height &&
      this.top(e) + e.view.element.getBoundingClientRect().height > position) {
      this.activate(e)
      e.activated = true
      if (this.current) this.activate(this.current)
    }
    this.remember()
    this.warm()
  }
  warm() {
    if (this.timer != null || this.warming || this.closed || !this.current) return
    this.timer = setTimeout(async () => {
      this.timer = null
      if (this.closed || this.busy) return
      this.warming = true
      const origin = this.current
      try {
      // Warm in both directions to a viewport beyond the visible region. A
      // short-chapter book may require more than the adjacent two documents.
      for (let n = 0; n < this.maxViews && !this.closed && !this.busy; n++) {
        const list = this.ordered
        if (!list.length) return
        const first = list[0], last = list.at(-1)
        const bottom = this.top(last) + last.view.element.getBoundingClientRect().height
        // Always prepare both immediate neighbors, even at the start of a
        // long chapter. Waiting until its last viewport is too late for a fling.
        const neighborNext = this.adjacent(this.current.index, 1)
        const neighborPrev = this.adjacent(this.current.index, -1)
        const next = (neighborNext != null && (!this.entries.has(neighborNext) || this.entries.get(neighborNext).detached)) ||
          bottom < this.container.scrollTop + this.height * 2
          ? this.adjacent(last.index, 1) : undefined
        const prev = (neighborPrev != null && (!this.entries.has(neighborPrev) || this.entries.get(neighborPrev).detached)) ||
          this.top(first) > this.container.scrollTop - this.height
          ? this.adjacent(first.index, -1) : undefined
        let added = false
        for (const index of [next, prev]) {
          if (index == null || this.closed || this.busy) continue
          try { added = !!await this.ensure(index) || added }
          catch { /* A speculative failure is retried by explicit navigation. */ }
        }
        if (!added) break
      }
      } finally {
        this.warming = false
        // A foreground jump can finish while this old warm-up is waiting.
        // Its warm() call was suppressed; now prepare the new neighborhood.
        if (!this.closed && this.current !== origin) this.warm()
      }
    }, 100)
  }
  resize() {
    if (this.closed || this.busy) return
    if (this.anchor && Math.abs(this.container.scrollTop - this.anchor.scroll) > 1) {
      this.track()
    } else this.compensate()
    const anchor = this.textAnchor
    if (anchor?.entry === this.current && this.entries.has(anchor.entry.index)) {
      const top = anchor.range.getBoundingClientRect?.().top
      if (Number.isFinite(top) && Math.abs(top - anchor.top) > .5) {
        this.container.scrollTop += top - anchor.top
        anchor.top = top
        this.remember()
      }
    }
    this.warm()
  }
  rememberText(range) {
    const top = range?.getBoundingClientRect?.().top
    this.textAnchor = Number.isFinite(top) && range.startContainer?.ownerDocument === this.current?.view.document
      ? { entry: this.current, range, top } : null
  }
  updateTail() {
    const last = this.ordered.at(-1)
    // A temporary loading tail allows short chapters to be prepended without
    // browser scroll clamping. It disappears when the next viewport is ready.
    const end = last ? this.top(last) + last.view.element.getBoundingClientRect().height : 0
    const needed = !last || this.adjacent(last.index, 1) != null
      ? Math.max(0, this.container.scrollTop + this.height * 1.5 - end) : 0
    const height = `${Math.min(this.height, needed)}px`
    if (this.tailSpace.style.height !== height) this.tailSpace.style.height = height
  }
  async autoScrollBy(distance, active = () => true) {
    if (this.closed || this.busy || !this.current || !active()) return 'inactive'
    this.scrolling++
    const origin = this.current
    this.scrollOrigin = origin
    const offset = this.top(origin) - this.container.scrollTop
    const start = () => this.top(origin) - offset
    try {
    for (let n = 0; n < this.maxViews && !this.closed && active(); n++) {
      const last = this.ordered.at(-1)
      if (this.top(last) + last.view.element.getBoundingClientRect().height >= start() + distance + this.height) break
      const index = this.adjacent(last.index, 1)
      if (index == null || !await this.ensure(index, true)) break
    }
    if (this.closed || !active() || !this.entries.has(origin.index)) return 'inactive'
    const last = this.ordered.at(-1)
    const end = this.top(last) + last.view.element.getBoundingClientRect().height
    const before = start()
    this.container.scrollTop = Math.max(0, Math.min(before + distance, end - this.height))
    const moved = this.container.scrollTop - before
    this.track(this.ordered)
    this.updateTail()
    return moved > 0 ? moved : this.adjacent(last.index, 1) == null ? 'end'
      : this.entries.size >= this.maxViews * 4 ? 'inactive' : 0
    } finally {
      this.scrolling--
      if (this.scrollOrigin === origin) this.scrollOrigin = null
    }
  }
  async scrollBy(distance) {
    if (this.closed || !this.current || !Number.isFinite(distance) || !distance) return
    this.busy = true
    this.scrolling++
    // Keep the origin relative to a retained document: prepending a previous
    // chapter changes scrollTop, but must not change the requested page step.
    const origin = this.current
    const offset = this.top(origin) - this.container.scrollTop
    const target = () => this.top(origin) - offset + distance
    try {
      for (let n = 0; n < this.maxViews && !this.closed; n++) {
        const list = this.ordered
        const edge = distance > 0 ? list.at(-1) : list[0]
        const covered = distance > 0
          ? this.top(edge) + edge.view.element.getBoundingClientRect().height >= target() + this.height
          : this.top(edge) <= target()
        if (covered) break
        const index = this.adjacent(edge.index, Math.sign(distance))
        if (index == null || !await this.ensure(index, true)) break
      }
      if (this.closed) return
      // Never land in the temporary loading spacer at the end of the window.
      const last = this.ordered.at(-1)
      const end = this.top(last) + last.view.element.getBoundingClientRect().height
      const desired = Math.max(0, Math.min(target(), end - this.height))
      const aligned = desired > 0 && desired < end - this.height
        ? this.alignScroll?.(desired, this.container.scrollTop) ?? desired : desired
      this.container.scrollTop = Math.max(0, Math.min(aligned, end - this.height))
    } finally {
      this.busy = false
      this.scrolling--
      this.track()
      if (!this.closed) this.updateTail()
    }
  }
  async goTo(index, anchor, select, scroll) {
    this.busy = true
    try {
      const entry = await this.ensure(index, true)
      if (!entry || this.closed) return
      this.trimTo(index)
      this.select(entry)
      await scroll(typeof anchor === 'function' ? anchor(entry.view.document) : anchor ?? 0, select)
      this.remember()
    } finally { this.busy = false; this.warm() }
  }
  trimTo(index) {
    // Keep an off-screen speaking document alive, but not in the visible flow
    // after an unrelated TOC jump. Restoring it never reloads its iframe.
    const keep = new Set([index])
    for (const dir of [-1, 1]) {
      let i = this.adjacent(index, dir)
      while (this.entries.has(i) && !this.entries.get(i).detached) {
        keep.add(i); i = this.adjacent(i, dir)
      }
    }
    for (const e of this.ordered) if (!keep.has(e.index)) {
      if (e.index === this.pinned) {
        e.detached = true; e.view.element.style.display = 'none'
      } else this.drop(e)
    }
  }
  destroy() {
    this.closed = true
    clearTimeout(this.timer)
    for (const job of this.loadQueue.splice(0)) this.finish(job)
    for (const entry of [...this.entries.values()]) this.drop(entry)
    this.current = null
    this.tailSpace.remove()
    this.container.style.display = ''
    this.container.style.flexDirection = ''
    this.container.style.overflowAnchor = ''
  }
}
