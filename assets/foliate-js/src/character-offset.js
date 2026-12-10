// Character offsets that a plugin's mark ranges and the reader's own position
// can both agree on.
//
// Extracted from book.js so the counting rule can be tested directly: a drift
// between how the reader reports its position and how a plugin measured its
// ranges puts labels over the wrong paragraph, and that is silent on device.

// Offset of a point inside `body`, counted the way the chapter text is built:
// every Text node under body, concatenated in document order.
//
// Measured with a Range rather than by matching text nodes. A position's
// startContainer is frequently an element (an empty paragraph, or a boundary
// between inline nodes) with a child index in startOffset; walking text nodes
// and looking for that element never matches, which is how every offset came
// back null on a real two-page spread while the unit tests stayed green.
//
// Returns null — never 0 — when the point is not inside this body. Zero would
// claim the reader sits at the chapter start and land every mark on the first
// paragraph instead of showing nothing.
export const characterOffsetOf = (body, container, startOffset) => {
    if (!body || !container) return null
    const doc = body.ownerDocument
    if (!doc) return null
    if (container !== body && !body.contains(container)) return null
    try {
        const range = doc.createRange()
        range.selectNodeContents(body)
        range.setEnd(container, startOffset ?? 0)
        return range.toString().length
    } catch (_) {
        // A detached node, or an offset past the end, is not measurable.
        return null
    }
}

// Offsets from the live chapter are relative to the requested text window.
export const chapterTextWindow = (text, { from, maxCharacters, offset }) => {
    const base = Number.isInteger(from) && from > 0 ? Math.min(from, text.length) : 0
    const end = Number.isInteger(maxCharacters) && maxCharacters > 0
        ? Math.min(base + maxCharacters, text.length)
        : text.length
    return {
        text: text.slice(base, end),
        offsetBase: base,
        characterOffset: Number.isInteger(offset) && offset >= base && offset < end
            ? offset - base
            : null,
        truncated: end < text.length,
    }
}
