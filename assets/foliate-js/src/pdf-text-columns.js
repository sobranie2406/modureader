// PDF content streams can paint columns and captions in arbitrary order.
// Use page units, independent of zoom, before the text layer enters the frame.
function groupLines(runs, em) {
    const rows = []
    for (const run of [...runs].sort((a, b) => b.y - a.y)) {
        let row = rows[rows.length - 1]
        if (!row || row.y - run.y > em * 0.6) {
            row = { y: run.y, runs: [] }
            rows.push(row)
        }
        row.runs.push(run)
    }
    for (const row of rows) {
        row.runs.sort((a, b) => a.left - b.left)
        row.lines = []
        for (const run of row.runs) {
            let line = row.lines[row.lines.length - 1]
            if (!line || run.left - line.right > em) {
                line = { left: run.left, right: run.right, runs: [] }
                row.lines.push(line)
            }
            line.right = Math.max(line.right, run.right)
            line.runs.push(run)
        }
    }
    return rows
}

// Require a common strip of whitespace between substantial lines on at least
// three rows. A single tab, an indent or a pair of page numbers is not a gutter.
function findGutter(rows, em) {
    const edges = []
    for (const { lines } of rows) {
        for (let i = 1; i < lines.length; i++) {
            const a = lines[i - 1], b = lines[i]
            if (Math.min(a.right - a.left, b.right - b.left) < 4 * em) continue
            edges.push([a.right + em / 2, 1], [b.left - em / 2, -1])
        }
    }
    let count = 0, best = 2, gutter
    for (const [x, delta] of edges.sort((a, b) => a[0] - b[0] || a[1] - b[1])) {
        count += delta
        if (count > best) {
            best = count
            gutter = x
        }
    }
    return gutter
}

function columnOrder(rows, em, depth = 0) {
    const x = depth < 3 ? findGutter(rows, em) : undefined
    if (x == null) return null
    const result = []
    let left = [], right = [], pairs = 0, changed = false
    const flush = () => {
        if (pairs >= 3) {
            for (const side of [left, right])
                result.push(...(columnOrder(side, em, depth + 1) ?? side.flatMap(row => row.lines)))
            changed = true
        } else {
            result.push(...[...left, ...right].sort((a, b) => b.y - a.y).flatMap(row => row.lines))
        }
        left = []; right = []; pairs = 0
    }
    for (const { y, lines } of rows) {
        // A full-width heading/caption separates independent column groups.
        if (lines.some(line => line.left < x && line.right > x)) {
            flush()
            result.push(...lines)
            continue
        }
        const a = lines.filter(line => line.right <= x)
        const b = lines.filter(line => line.left >= x)
        if (a.length) left.push({ y, lines: a })
        if (b.length) right.push({ y, lines: b })
        if (a.length && b.length) pairs++
    }
    flush()
    return changed ? result : null
}

export function orderPdfTextLayer(layer, items, divs) {
    if (items.length < 6 || items.length !== divs.length || !layer.firstChild) return
    const runs = [], horizontal = [], credits = []
    for (const [i, item] of items.entries()) {
        if (typeof item.str !== 'string') return
        if (!item.str.trim()) continue
        if (item.dir !== 'ltr' || divs[i].parentNode !== layer) return
        const [a, b, , , left, y] = item.transform
        const run = { left, right: left + item.width, y, height: item.height, node: divs[i] }
        runs.push(run)
        // Magazines often paint a rotated photo credit between two body lines.
        if (Math.abs(b) > Math.abs(a) * 10) credits.push(run)
        else if (a > 0 && Math.abs(b) <= a * 0.05 && item.height > 0 && item.width > 0)
            horizontal.push(run)
        else return
    }
    if (horizontal.length < 6 || credits.length > horizontal.length / 5) return
    const heights = horizontal.map(run => run.height).sort((a, b) => a - b)
    const em = heights[Math.floor(heights.length / 2)]
    const lines = columnOrder(groupLines(horizontal, em), em)
    if (!lines) return
    if (credits.length) lines.push({ runs: credits })
    layer.id = 'modu-pdf-columns'
    if (lines.flatMap(line => line.runs).every((run, i) => run === runs[i])) return

    // Keep PDF.js whitespace and line breaks attached to their preceding span.
    const children = Array.from(layer.children)
    const indices = new Map(children.map((node, i) => [node, i]))
    const fragment = layer.ownerDocument.createDocumentFragment()
    const first = indices.get(runs[0].node)
    for (let i = 0; i < first; i++) fragment.append(children[i])
    for (let i = 0; i < runs.length; i++)
        runs[i].end = indices.get(runs[i + 1]?.node) ?? children.length
    for (const line of lines) {
        for (const run of line.runs)
            for (let j = indices.get(run.node); j < run.end; j++) fragment.append(children[j])
        if (fragment.lastChild.localName !== 'br') {
            const br = layer.ownerDocument.createElement('br')
            br.setAttribute('role', 'presentation')
            fragment.append(br)
        }
    }
    layer.append(fragment)
    // New CFIs include the layer ID. Older ones refer to the original child order.
    const order = []
    Array.from(layer.children).forEach((node, i) => {
        if (indices.has(node)) order[indices.get(node)] = i
    })
    layer.dataset.moduSourceOrder = order.join(',')
}
