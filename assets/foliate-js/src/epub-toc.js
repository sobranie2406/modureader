// Read publisher markup before translation or other display transforms.
const english = /^(?:(?:chap(?:ter)?\.?|part|book|vol(?:ume)?\.?|section|unit|appendix)\s*(?:\d+|[ivxlcdm]+|[a-z]|zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[- ](?:one|two|three|four|five|six|seven|eight|nine))?)|prologue|epilogue|introduction|conclusion|preface|foreword|afterword|acknowledg[e]?ments)(?:$|[.：:—–-]|\s)/i
const chinese = /^(?:第[零〇一二三四五六七八九十百千万萬两兩\d]+(?:章|回|卷|节|節|篇|部[分]?|集)|卷[零〇一二三四五六七八九十百千万萬两兩\d]+|(?:序章|前言|序言|楔子|引言|尾声|尾聲|后记|後記|附录|附錄)(?:$|[\s：:—-]))/
const candidates = 'h1,h2,h3,h4,h5,h6,p,[role="heading"]'

export function usableToc(items, paths) {
    const result = []
    for (const item of items ?? []) {
        const subitems = usableToc(item.subitems, paths)
        const href = paths.has(item.href?.split('#')[0]) ? item.href : ''
        if (item.label && (href || subitems.length))
            result.push({ ...item, href, subitems })
        else result.push(...subitems)
    }
    return result
}

export async function detectTocLanguage(book) {
    const langs = book.metadata.language ?? []
    for (const lang of langs) {
        if (/^(en|eng)(?:[-_]|$)/i.test(lang)) return 'en'
        if (/^(zh|zho|chi|cmn)(?:[-_]|$)/i.test(lang)) return 'zh'
    }
    // Missing or unhelpful metadata: bound import work even on large books.
    const sections = book.sections.filter(s => s.linear !== 'no')
    for (const i of new Set([0, 1, Math.floor(sections.length / 2)])) {
        const section = sections[i]
        if (!section || section.size > 1024 * 1024) continue
        try {
            const text = (await section.createDocument()).body?.textContent?.slice(0, 4096) ?? ''
            const han = text.match(/[\u3400-\u9fff]/g)?.length ?? 0
            const latin = text.match(/[a-z]/gi)?.length ?? 0
            if (han >= 20 && han * 3 >= latin) return 'zh'
            if (latin >= 80 && latin > han * 3) return 'en'
        } catch { /* A broken section should not prevent import. */ }
    }
    return null
}

// Reuse the original positions while progress tracking checks multiple headings.
const anchors = new WeakMap()
export function tocAnchor(doc, id) {
    const match = /^modu-heading-(\d+)$/.exec(id)
    if (!match || !doc.body) return null
    if (!anchors.has(doc)) anchors.set(doc, doc.body.querySelectorAll(candidates))
    return anchors.get(doc)[Number(match[1])]
}

export async function buildHeadingToc(sections, language) {
    const matches = { en: [], zh: [] }
    const headings = []
    for (const section of sections) {
        if (section.linear === 'no') continue
        let doc
        try { doc = await section.createDocument() } catch { continue }
        if (!doc?.body) continue
        let first
        const nodes = doc.body.querySelectorAll(candidates)
        for (const [i, node] of nodes.entries()) {
            const label = node.textContent.replace(/\s+/g, ' ').trim()
            if (!label || label.length > 120) continue
            const heading = node.localName !== 'p' || node.getAttribute('role') === 'heading'
            if (!heading && label.length > 80) continue
            const normalized = label.normalize('NFKC')
            const kind = english.test(normalized) ? 'en' : chinese.test(normalized) ? 'zh' : null
            if (!heading && (!kind || /[。！？.!?]$/.test(normalized))) continue
            if (node.closest('nav,aside,[hidden],[aria-hidden="true"]')) continue
            const id = node.id || 'modu-heading-' + i
            const item = { label, href: section.id + '#' + id }
            if (heading) first ??= item
            if (kind) matches[kind].push(item)
        }
        if (first) headings.push(first)
    }
    const preferred = matches[language] ?? (matches.zh.length > matches.en.length ? matches.zh : matches.en)
    return preferred.length ? preferred : headings
}
