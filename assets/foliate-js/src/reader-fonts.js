// Limit the English face even when the imported file also contains CJK glyphs.
// Chinese/full-width punctuation (and curly quotes used in Chinese) stays with
// the body face. No text nodes are split: selection/CFIs/TTS remain unchanged.
export const englishUnicodeRange = 'U+0000-024F, U+1E00-1EFF, U+2000-200A, U+2010-2011, U+2022, U+20A0-20CF';
const nonEnglishUnicodeRange = 'U+0250-1DFF, U+1F00-1FFF, U+200B-200F, U+2012-2021, U+2023-209F, U+20D0-10FFFF';
const bookMarker = '/* modu-book-font-fallback */';
const bookFamily = 'var(--modu-book-font-family, serif)';
const quote = value => '"' + String(value).replace(/[\\"\n\r\f]/g,
  char => '\\' + char.charCodeAt(0).toString(16) + ' ') + '"';

export function readerFontCSS({ fontName = 'book', fontPath = '',
  englishFontName, englishFontPath } = {}) {
  let faces = '';
  const deviceFamily = (name, path) => name === 'deviceFamily' && path?.startsWith('device:') ? path.slice(7) : null;
  const deviceBody = deviceFamily(fontName, fontPath);
  const body = fontName === 'book' ? null : fontName === 'system'
    ? 'system-ui' : deviceBody ? quote(deviceBody) + ', serif' : quote(fontName);
  if (englishFontName === 'book') {
    if (!body) return { faces: '', family: '' };
    const source = deviceBody ? `local(${quote(deviceBody)})`
      : fontName === 'system'
        ? 'local("PingFangSC-Regular"), local("Microsoft YaHei UI"), local("Noto Sans CJK SC"), local("Noto Sans SC"), local("Droid Sans Fallback")'
        : fontPath ? `url(${quote(fontPath)})` : null;
    if (!source) return { faces: '', family: '' };
    return {
      faces: `@font-face { font-family: ModuNonEnglish; src: ${source}; unicode-range: ${nonEnglishUnicodeRange}; font-display: block; }`,
      family: `${bookMarker}
        --modu-body-font-family: ${bookFamily};
        font-family: ModuNonEnglish, ${bookFamily} !important;`,
    };
  }
  if (body && fontName !== 'system' && fontName !== 'deviceFamily' && fontPath) {
    faces += `@font-face { font-family: ${body}; src: url(${quote(fontPath)}); font-display: block; }`;
  }
  if (!englishFontName || englishFontName === 'follow' ||
      (englishFontName !== 'system' && !englishFontPath)) {
    return { faces, family: body ? `font-family: ${body} !important;` : '' };
  }
  const deviceEnglish = deviceFamily(englishFontName, englishFontPath);
  const english = quote('ModuEnglish_' + (deviceEnglish ?? englishFontName));
  const source = deviceEnglish ? `local(${quote(deviceEnglish)})` : englishFontName === 'system'
    ? 'local("Arial"), local("Roboto"), local("Noto Sans"), local("DejaVu Sans"), local("Liberation Sans")'
    : `url(${quote(englishFontPath)})`;
  faces += `@font-face { font-family: ${english}; src: ${source}; unicode-range: ${englishUnicodeRange}; font-display: block; }`;
  const fallback = body ?? bookFamily;
  return { faces, family: `${body ? '' : bookMarker}
    --modu-body-font-family: ${fallback};
    font-family: ${english}, ${fallback} !important;` };
}

const captured = new WeakSet();
// Preserve publisher faces when a reader font overrides only part of the text. Called
// before font discovery/pagination for ordinary, preloaded and footnote frames.
export function captureBookFontFamilies(doc, styles, ownStyles = []) {
  if (!doc?.body || captured.has(doc) || !String(styles).includes(bookMarker)) return;
  const saved = ownStyles.map(style => style.textContent);
  let families;
  try {
    ownStyles.forEach(style => { style.textContent = ''; });
    const elements = [doc.documentElement, doc.body, ...doc.body.querySelectorAll('*')];
    // Read all computed styles before writing to avoid per-element reflow.
    families = elements.filter(el => el.style).map(el =>
      [el, doc.defaultView.getComputedStyle(el).fontFamily || 'serif']);
  } finally {
    ownStyles.forEach((style, i) => { style.textContent = saved[i]; });
  }
  for (const [el, family] of families) el.style.setProperty('--modu-book-font-family', family);
  captured.add(doc);
}
