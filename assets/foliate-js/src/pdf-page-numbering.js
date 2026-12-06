const contentsHeading = value => /^(?:目录|目錄|目次|table\s+of\s+contents|contents)$/iu
    .test(value.normalize('NFKC').trim().replace(/([\u3400-\u9fff])\s+(?=[\u3400-\u9fff])/gu, '$1'))
const chapterHeading = /^(?:第\s*[零一二三四五六七八九十百千0-9]+\s*[章节卷编篇部]|(?:chapter|part|section)\s+(?:[0-9]+|[ivxlcdm]+|one|two|three|four|five)\b)/iu
const preliminary = /^(?:前言|序言|自序|序$|出版说明|译者序|凡例|导读|preface|foreword|acknowledg)/iu
const contentsEntry = /(?:[.．·…]{2,}\s*|\s+)(?:\d{1,5}|[ivxlcdm]{1,8})\s*$/iu

const hasContentsNumber = line => contentsEntry.test(line) &&
    (!chapterHeading.test(line) || chapterHeading.test(line.replace(contentsEntry, '')))

const readLines = items => {
    const lines = []
    let line = '', baseline
    for (const item of items) {
        if (typeof item.str !== 'string') continue
        const y = item.transform?.[5]
        if (line && Number.isFinite(y) && Number.isFinite(baseline) && Math.abs(y - baseline) > 2) {
            lines.push(line.trim())
            line = ''
        }
        if (!line) baseline = y
        line += (line ? ' ' : '') + item.str
        if (item.hasEOL) {
            if (line.trim()) lines.push(line.trim())
            line = ''
        }
    }
    if (line.trim()) lines.push(line.trim())
    return lines
}

export const detectPdfPageNumbering = async (pdf, outline = [], active = () => true) => {
    const labels = await pdf.getPageLabels?.().catch(() => null)
    if (labels?.length === pdf.numPages &&
        labels.some((label, index) => label && label !== String(index + 1))) return { labels }

    const items = []
    const collect = nodes => {
        for (const node of nodes ?? []) {
            if (Number.isInteger(node.startPage)) items.push(node)
            collect(node.subitems)
        }
    }
    collect(outline)
    const contentsItem = items.find(item => contentsHeading(item.label))
    let contentsStart = contentsItem?.startPage
    if (contentsStart != null) {
        const body = items.filter(item => item.startPage > contentsStart &&
            chapterHeading.test(item.label))
            .sort((a, b) => a.startPage - b.startPage)[0]
        if (body) return { contentsStart, bodyStart: body.startPage }
    }

    // shortcut: inspect the front matter only. Image-only or unusually long
    // front matter can use a manual breakpoint when the PDF has no outline.
    let limit = Math.min(pdf.numPages, (contentsStart ?? 1) + 47)
    let blankPages = 0, seenEntries = false, firstChapter
    for (let page = contentsStart ?? 1; page <= limit && active(); page++) {
        const content = await pdf.getPage(page).then(source => source.getTextContent()).catch(() => null)
        if (!active()) break
        const lines = readLines(content?.items ?? []).filter(Boolean)
        const headings = lines.slice(0, 6)
        if (!contentsStart) {
            if (!headings.some(contentsHeading)) {
                blankPages = lines.length ? 0 : blankPages + 1
                if (blankPages >= 8) break
                continue
            }
            contentsStart = page
            limit = Math.min(pdf.numPages, page + 47)
        }
        const entries = lines.filter(hasContentsNumber)
        if (entries.length) {
            seenEntries ||= entries.length >= 2 || entries.some(line => /[.．·…]{2}/u.test(line))
            const title = entries[0].replace(contentsEntry, '').trim()
            if (!firstChapter && (title.length >= 4 || /[\u3400-\u9fff]{2}/u.test(title)) && !preliminary.test(title)) firstChapter = title
        }
        if (page === contentsStart || headings.some(contentsHeading) ||
            !lines.length || headings.slice(0, 2).some(line => preliminary.test(line))) continue
        const chapter = headings.some(line => chapterHeading.test(line) && !hasContentsNumber(line))
        const matchesEntry = firstChapter && headings.some(line => line.toLowerCase() === firstChapter.toLowerCase())
        if (entries.length < 2 && (chapter || (seenEntries && (matchesEntry ||
            lines.filter(line => line.length >= 35 && !hasContentsNumber(line)).length >= 2)))) {
            return { contentsStart, bodyStart: page }
        }
    }
    return {}
}
