// Wait for requested faces; on an actual failure use the browser's generic
// serif font only for affected text. A slow font is not a failed font.
const fallbacks = new WeakMap();
const waits = new WeakMap();

// A new user style/font choice must not be masked by a previous fallback.
export function clearReaderFontFallback(doc) {
  waits.delete(doc);
  for (const [el, original] of fallbacks.get(doc) ?? []) {
    if (original.value) el.style.setProperty('font-family', original.value, original.priority);
    else el.style.removeProperty('font-family');
  }
  fallbacks.delete(doc);
}

function useGenericFont(doc, elements) {
  if (!elements.length || elements.some(el => !el?.style?.setProperty)) return false;
  let saved = fallbacks.get(doc);
  if (!saved) { saved = new Map(); fallbacks.set(doc, saved); }
  for (const el of elements) {
    if (!saved.has(el)) saved.set(el, {
      value: el.style.getPropertyValue('font-family'),
      priority: el.style.getPropertyPriority('font-family'),
    });
    // Unquoted CSS generic family: no font file or network request required.
    // Inline !important also wins over publisher !important declarations.
    el.style.setProperty('font-family', 'serif', 'important');
  }
  doc.body?.getBoundingClientRect();
  return true;
}

// Scale resolved sizes so dimensions set in px by the publisher also respond.
const publisherFontSizes = new WeakMap();

export function applyPublisherFontScale(doc, styles) {
  const previous = publisherFontSizes.get(doc);
  for (const { el, value, priority, hadStyle } of previous ?? []) {
    if (value) el.style.setProperty('font-size', value, priority);
    else el.style.removeProperty('font-size');
    if (!hadStyle && !el.style.length) el.removeAttribute('style');
  }
  publisherFontSizes.delete(doc);

  const match = String(styles).match(/--modu-publisher-font-scale: ([\d.]+);/);
  const scale = Number(match?.[1]);
  if (!Number.isFinite(scale) || scale <= 0 || scale === 1 || !doc?.defaultView || !doc.body) return;
  const elements = new Set();
  const walker = doc.createTreeWalker(doc.body, 4); // SHOW_TEXT
  for (let node; (node = walker.nextNode());) {
    if (!node.textContent.trim() || node.parentElement.closest('script,style,template,svg,math')) continue;
    for (let el = node.parentElement; el && !elements.has(el); el = el.parentElement)
      elements.add(el);
  }

  const sizes = [];
  // Measure all original sizes before writing, so relative sizes scale once.
  for (const el of elements) {
    const size = parseFloat(doc.defaultView.getComputedStyle(el).fontSize);
    if (!Number.isFinite(size)) continue;
    sizes.push({
      el, size, hadStyle: el.hasAttribute('style'),
      value: el.style.getPropertyValue('font-size'),
      priority: el.style.getPropertyPriority('font-size'),
    });
  }
  publisherFontSizes.set(doc, sizes);
  for (const { el, size } of sizes)
    el.style.setProperty('font-size', `${size * scale}px`, 'important');
}

export async function waitForReaderFonts(doc, signal) {
  if (signal?.aborted) return false;
  if (!doc.fonts) return true;
  const token = waits.get(doc) ?? {};
  waits.set(doc, token);
  const active = () => !signal?.aborted && waits.get(doc) === token;
  doc.body?.getBoundingClientRect();
  // A chapter using only system fonts (or already decoded faces) needs no
  // per-text-node discovery. Force layout above so requested faces are known.
  // Do not take this path with unloaded/error faces: subset fonts and the
  // failure fallback still need the actual text coverage below.
  if (doc.fonts.status === 'loaded' && doc.fonts[Symbol.iterator] &&
      [...doc.fonts].every(face => face.status === 'loaded')) return active();
  const requests = new Map();
  if (doc.createTreeWalker && doc.defaultView && doc.fonts.load && doc.body) {
    const walker = doc.createTreeWalker(doc.body, 4); // SHOW_TEXT
    const styles = new WeakMap();
    for (let node; (node = walker.nextNode());) {
      const el = node.parentElement;
      if (!el || !node.textContent.trim() || el.closest('script, style, template, [hidden]')) continue;
      let font = styles.get(el);
      if (font === undefined) {
        const style = doc.defaultView.getComputedStyle(el);
        font = style.display === 'none' || style.visibility === 'hidden' || !el.getClientRects().length
          ? null : `${style.fontStyle || 'normal'} ${style.fontWeight || '400'} ${style.fontSize || '16px'} ${style.fontFamily}`;
        styles.set(el, font);
      }
      if (!font) continue;
      if (!requests.has(font)) requests.set(font, {chars: new Set(), elements: new Set()});
      const request = requests.get(font);
      request.elements.add(el);
      for (const char of node.textContent) request.chars.add(char);
    }
  }
  let cancel;
  try {
    const ready = requests.size
      ? Promise.all([...requests].map(async ([font, {chars, elements}]) => {
        const text = [...chars].join('');
        try {
          if (!doc.fonts.check?.(font, text)) await doc.fonts.load(font, text);
          return active();
        } catch {
          if (!active()) return false;
          // A rejected Latin subset must not replace a working CJK face on
          // every paragraph sharing its stack. Keep native per-glyph fallback.
          const style = doc.defaultView.getComputedStyle(elements.values().next().value);
          const body = /^["']?ModuEnglish_/.test(style.fontFamily) &&
            style.getPropertyValue('--modu-body-font-family').trim();
          if (body) {
            const bodyFont = `${style.fontStyle || 'normal'} ${style.fontWeight || '400'} ${style.fontSize || '16px'} ${body}`;
            try {
              if (!doc.fonts.check?.(bodyFont, text)) await doc.fonts.load(bodyFont, text);
              return active();
            } catch { /* The body face also failed. */ }
          }
          return active() && useGenericFont(doc, [...elements]);
        }
      })).then(results => results.every(Boolean))
      : (doc.createTreeWalker ? Promise.resolve(true) : Promise.resolve(doc.fonts.ready)
        .then(() => true, () => active() && useGenericFont(doc,
          [doc.documentElement, doc.body, ...(doc.body?.querySelectorAll?.('*') ?? [])].filter(Boolean))));
    return await Promise.race([ready.then(result => {
      if (signal?.aborted) return false;
      // A style change during initial chapter loading invalidates the old
      // request, not the chapter. Recheck the newly selected font instead.
      if (waits.get(doc) !== token) return waitForReaderFonts(doc, signal);
      return result;
    }, () => false),
      new Promise(resolve => {
        cancel = () => resolve(false);
        signal?.addEventListener('abort', cancel, { once: true });
      })]);
  } catch {
    return false;
  } finally {
    if (cancel) signal?.removeEventListener('abort', cancel);
  }
}
