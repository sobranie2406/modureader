import { chapterCounter } from './chapter-word-count.js'
import { mangaReader } from './manga-bubbles.js'
import { chapterTextWindow, characterOffsetOf } from './character-offset.js'
console.log('book.js')
console.log('AnxUA', navigator.userAgent)

import './view.js'
import { applyTextFilters } from './text-filter.js'
import { reverseSinglePage } from './document-reading-options.js'
import { BookImageGallery, imageDataUrl } from './image-gallery.js'
import { applyReaderMotion, reducedReaderMotionCSS } from './reader-motion.js'
import { detectDocumentReadingMode, resolveDocumentReadingMode } from './document-reading-mode.js'
import { FootnoteHandler } from './footnotes.js'
import { attachFootnoteSizing, footnoteLayoutCSS, footnoteFontSize } from './footnote-size.js'
import { applyFootnoteTypography } from './footnote-typography.js'
import { TtsNavigator } from './tts-navigation.js'
import { installQuickMark, planQuickMarkMerge } from './quick-mark.js'
import { installDesktopPageInput } from './desktop-page-input.js'
import { readerSelectionCSS } from './selection-style.js'
import { readerFontCSS } from './reader-fonts.js'
import { readerFontWeightCSS } from './reader-font-weight.js'
import { ReaderAutoScroll } from './reader-auto-scroll.js'
import { applyCustomHighlights } from './custom-highlight.js'
import { applyVerticalPageChrome } from './vertical-page-chrome.js'
import { installSettledSelection } from './settled-selection.js'
import { installSmartSelection, isInitialSmartSelection, selectionLanguage } from './smart-selection.js'
import { installSelectionNavigation } from './selection-navigation.js'
import { analyzeEpubSection, samplePageIndices, summarizePages, checkCancelled } from './document-analysis.js'
import { resolveReflowRegion } from './pdf-reading-layout.js'
import { selectionAnnotationIds } from './selection-annotations.js'
import { Overlayer } from './overlayer.js'
import { collapse, compare, fromRange, toRange } from './epubcfi.js'
const { configure, ZipReader, BlobReader, TextWriter, BlobWriter } =
  await import('./vendor/zip.js')
const { EPUB } = await import('./epub.js')

var isPdf = false;
let quickMarkEnabled = false;
let quickMarkShowMenu = false;
let quickMarkColor = '#ffd54f';
const quickMarkDocuments = new WeakMap();
const desktopInputDocuments = new WeakMap();
const smartSelectionDocuments = new WeakMap();
const selectionNavigationDocuments = new WeakMap();
const settledSelectionDocuments = new WeakMap();
const highlightWarnings = new Set();
const highlightSignatures = new WeakMap();
const updateCustomHighlights = (doc, force = false) => {
  applyTextFilters(doc, style.customTextFilters ?? []);
  const rules = style.customCSSEnabled ? style.customHighlightRules : [];
  const signature = JSON.stringify(rules ?? []);
  if (!force && highlightSignatures.get(doc) === signature) return;
  highlightSignatures.set(doc, signature);
  return applyCustomHighlights(doc, rules, {
    onStatus: status => {
      if (highlightWarnings.has(status)) return;
      highlightWarnings.add(status);
      void callFlutter('onCustomHighlightStatus', status).catch(() => {});
    }
  });
};

const getPosition = (target) => {
  const clamp01 = value => Math.min(Math.max(value, 0), 1);

  const frameRect = (framePos, elementRect, scaleX = 1, scaleY = 1) => {
    return {
      left: scaleX * elementRect.left + framePos.left,
      right: scaleX * elementRect.right + framePos.left,
      top: scaleY * elementRect.top + framePos.top,
      bottom: scaleY * elementRect.bottom + framePos.top
    };
  };
  const rootNode = target.getRootNode?.() ?? target?.endContainer?.getRootNode?.();
  const frameElement = rootNode?.defaultView?.frameElement;

  let scaleX = 1, scaleY = 1;
  if (frameElement) {
    const transform = getComputedStyle(frameElement).transform;
    const matches = transform.match(/matrix\((.+)\)/);
    if (matches) {
      [scaleX, , , scaleY] = matches[1].split(/\s*,\s*/).map(Number);
    }
  }

  const frame = frameElement?.getBoundingClientRect() ?? { top: 0, left: 0 };

  const rects = Array.from(target.getClientRects());
  if (!rects.length) {
    return {
      left: 0,
      top: 0,
      right: 0,
      bottom: 0
    };
  }
  const frameRects = rects.map(rect => {
    if (rootNode?.pdfClientPoint) {
      const points = [[rect.left, rect.top], [rect.right, rect.top],
        [rect.left, rect.bottom], [rect.right, rect.bottom]]
        .map(([x, y]) => rootNode.pdfClientPoint(x, y));
      return { left: Math.min(...points.map(p => p.x)), right: Math.max(...points.map(p => p.x)),
        top: Math.min(...points.map(p => p.y)), bottom: Math.max(...points.map(p => p.y)) };
    }
    return frameRect(frame, rect, scaleX, scaleY);
  });

  const boundingRect = frameRects.reduce((acc, rect) => ({
    left: Math.min(acc.left, rect.left),
    top: Math.min(acc.top, rect.top),
    right: Math.max(acc.right, rect.right),
    bottom: Math.max(acc.bottom, rect.bottom)
  }), { ...frameRects[0] });

  const screenWidth = window.innerWidth;
  const screenHeight = window.innerHeight;

  return {
    left: clamp01(boundingRect.left / screenWidth),
    top: clamp01(boundingRect.top / screenHeight),
    right: clamp01(boundingRect.right / screenWidth),
    bottom: clamp01(boundingRect.bottom / screenHeight)
  };
};

const getSelectionRange = (selection) => {
  if (!selection?.rangeCount) return null;
  const range = selection.getRangeAt(0);
  return range.collapsed ? null : range;
};

const CONTEXT_WINDOW_CHARS = 120;
const MAX_CONTEXT_CHARS = 600;

const _collapseWhitespace = (text) =>
  typeof text === 'string'
    ? text.replace(/\s+/g, ' ').trim()
    : '';

const textWithoutRuby = (range, original) => {
  const container = range.commonAncestorContainer;
  const el = container.nodeType === 1 ? container : container.parentElement;
  if (el?.closest('rt,rp')) return '';
  if (container.nodeType === 3 || !el?.querySelector('rt,rp')) return original ?? range.toString();
  const fragment = range.cloneContents();
  const readings = fragment.querySelectorAll('rt,rp');
  if (!readings.length) return original ?? range.toString();
  for (const reading of readings) reading.remove();
  return fragment.textContent;
};

const buildRangeContextText = (range, selectedText) => {
  if (!range) return '';
  const block = node => {
    const element = node.nodeType === 1 ? node : node.parentElement;
    return element?.closest('p, li, dt, dd, blockquote, figcaption, pre, td, th, h1, h2, h3, h4, h5, h6, div, body')
      ?? element;
  };
  // Page alignment splits text into inline runs; use logical paragraph boundaries.
  const before = range.cloneRange();
  before.selectNodeContents(block(range.startContainer));
  before.setEnd(range.startContainer, range.startOffset);
  const after = range.cloneRange();
  after.selectNodeContents(block(range.endContainer));
  after.setStart(range.endContainer, range.endOffset);
  const text = textWithoutRuby(before).slice(-CONTEXT_WINDOW_CHARS)
    + (selectedText ?? textWithoutRuby(range)) + textWithoutRuby(after).slice(0, CONTEXT_WINDOW_CHARS);
  return _collapseWhitespace(text).slice(0, MAX_CONTEXT_CHARS);
};

const handleSelection = (view, doc, index) => {
  if (doc.__moduQuickMarkEnabled || doc.__moduSelectionDragging) return;
  const selection = doc.getSelection();
  const range = getSelectionRange(selection);

  if (!range) return;

  const position = getPosition(range);
  const cfi = view.getCFI(index, range);
  const lang = selectionLanguage(range.startContainer, view.language?.canonical || style.selectionLocale);

  let text = selection.toString();
  if (!text) {
    const newSelection = range.startContainer.ownerDocument.getSelection();
    newSelection.removeAllRanges();
    newSelection.addRange(range);
    text = newSelection.toString();
  }

  text = textWithoutRuby(range, text);
  const contextText = buildRangeContextText(range, text);

  onSelectionEnd({
    index,
    range,
    lang,
    cfi,
    pos: position,
    text,
    contextText,
    annotationIds: view.getSelectionAnnotationIds?.(cfi) ?? [],
  });
};


const setSelectionHandler = (view, doc, index) => {
  const platform = style.readerPlatform;
  const harmony = platform ? platform === 'ohos' : /OpenHarmony/i.test(navigator.userAgent);
  const android = platform ? platform === 'android' : !harmony && navigator.userAgent.includes('Android');
  const mac = platform ? platform === 'macos' : navigator.platform.includes('Mac');
  const windows = platform ? platform === 'windows' : navigator.platform.includes('Win');
  const appleTouch = platform ? platform === 'ios' : /iPhone|iPad|iPod/.test(navigator.platform + ' ' + navigator.userAgent)
    || (mac && navigator.maxTouchPoints > 1);
  // Release UIKit's recognizer before a long press starts, not after it has
  // already captured the finger. Fixed-layout/PDF selection remains native.
  if (appleTouch) callFlutter('onReaderTextInteraction', view.isFixedLayout);
  smartSelectionDocuments.get(doc)?.destroy();
  selectionNavigationDocuments.get(doc)?.destroy();
  const selectionNavigation = installSelectionNavigation(doc, {
    view, isInitialSelection: range => isInitialSmartSelection(doc, range),
    safeInsets: () => style.selectionSafeInsets,
  });
  selectionNavigationDocuments.set(doc, selectionNavigation);
  smartSelectionDocuments.set(doc, installSmartSelection(doc, {
    enabled: () => !view.isFixedLayout,
    paragraph: () => style.longPressSelectParagraph === true,
    locale: () => view.language?.canonical || style.selectionLocale,
    nativeTouchSelection: android,
    textSelectionHighlight: !view.isFixedLayout,
    selectionNavigation,
    segmentWord: android
      ? request => callFlutter('onReaderWordBounds', request) : undefined,
    segmentParagraph: android
      ? request => callFlutter('onReaderParagraphWords', request) : undefined,
    onAdjusted: () => selectionNavigation.reset(),
  }));
  let hasActiveSelection = false;
  let lastPointerUpRange = null;
  doc.__anxSelectionClearedAt = 0;
  doc.__anxSuppressClick = false;

  // Notify Flutter when the selection collapses so it can hide the context menu.
  const handleSelectionStateChange = () => {
    const selectionRange = getSelectionRange(doc.getSelection());
    if (selectionRange) {
      hasActiveSelection = true;
      doc.__anxSelectionClearedAt = 0;
      doc.__anxSuppressClick = false;
      return;
    }

    if (!hasActiveSelection) return;
    hasActiveSelection = false;
    lastPointerUpRange = null;
    doc.__anxSelectionClearedAt = Date.now();
    doc.__anxSuppressClick = true;
    selectionNavigation.reset();
    callFlutter('onSelectionCleared');
  };

  doc.addEventListener('selectionchange', handleSelectionStateChange);

  const publishSelection = () => {
    const range = getSelectionRange(doc.getSelection());
    if (!range || doc.__moduSelectionDragging || doc.__moduQuickMarkEnabled) return;
    if (lastPointerUpRange && lastPointerUpRange.startContainer === range.startContainer &&
        lastPointerUpRange.startOffset === range.startOffset && lastPointerUpRange.endContainer === range.endContainer &&
        lastPointerUpRange.endOffset === range.endOffset) return;
    lastPointerUpRange = range.cloneRange();
    handleSelection(view, doc, index);
  };

  // Native touch handles may move without delivering pointerup to the chapter.
  settledSelectionDocuments.get(doc)?.();
  const cleanups = [() => doc.removeEventListener('selectionchange', handleSelectionStateChange)];
  const on = (name, listener) => {
    doc.addEventListener(name, listener);
    cleanups.push(() => doc.removeEventListener(name, listener));
  };
  if (appleTouch || (!mac && !windows)) {
    cleanups.push(installSettledSelection(doc, {
      getRange: () => getSelectionRange(doc.getSelection()),
      beforeSelection: () => smartSelectionDocuments.get(doc)?.beforeSelection?.(),
      onSelection: () => handleSelection(view, doc, index),
      delay: harmony ? 600 : 200,
    }));
  } else {
    if (windows) on('contextmenu', e => e.preventDefault());
    if (windows && navigator.maxTouchPoints > 0) {
      let mouseDown = false, timer;
      on('pointerdown', e => { mouseDown = e.pointerType === 'mouse'; clearTimeout(timer); });
      on('pointerup', e => {
        mouseDown = false;
        if (e.pointerType !== 'touch') publishSelection();
      });
      on('pointercancel', () => { mouseDown = false; });
      on('selectionchange', () => {
        clearTimeout(timer);
        if (!mouseDown && getSelectionRange(doc.getSelection())) timer = setTimeout(publishSelection, 500);
      });
      cleanups.push(() => clearTimeout(timer));
    } else on('pointerup', publishSelection);
  }
  settledSelectionDocuments.set(doc, () => cleanups.forEach(remove => remove()));

}
const isZip = async file => {
  const arr = new Uint8Array(await file.slice(0, 4).arrayBuffer())
  return arr[0] === 0x50 && arr[1] === 0x4b && arr[2] === 0x03 && arr[3] === 0x04
}

const isPDF = async file => {
  const arr = new Uint8Array(await file.slice(0, 5).arrayBuffer())
  return arr[0] === 0x25
    && arr[1] === 0x50 && arr[2] === 0x44 && arr[3] === 0x46
    && arr[4] === 0x2d
}

const makeZipLoader = async file => {
  configure({ useWebWorkers: false })
  const reader = new ZipReader(new BlobReader(file))
  const entries = await reader.getEntries()
  const map = new Map(entries.map(entry => [entry.filename, entry]))
  const load = f => (name, ...args) =>
    map.has(name) ? f(map.get(name), ...args) : null
  const loadText = load(entry => entry.getData(new TextWriter()))
  const loadBlob = load((entry, type) => entry.getData(new BlobWriter(type)))
  const getSize = name => map.get(name)?.uncompressedSize ?? 0
  return { entries, loadText, loadBlob, getSize }
}

const getFileEntries = async entry => entry.isFile ? entry
  : (await Promise.all(Array.from(
    await new Promise((resolve, reject) => entry.createReader()
      .readEntries(entries => resolve(entries), error => reject(error))),
    getFileEntries))).flat()

const makeDirectoryLoader = async entry => {
  const entries = await getFileEntries(entry)
  const files = await Promise.all(
    entries.map(entry => new Promise((resolve, reject) =>
      entry.file(file => resolve([file, entry.fullPath]),
        error => reject(error)))))
  const map = new Map(files.map(([file, path]) =>
    [path.replace(entry.fullPath + '/', ''), file]))
  const decoder = new TextDecoder()
  const decode = x => x ? decoder.decode(x) : null
  const getBuffer = name => map.get(name)?.arrayBuffer() ?? null
  const loadText = async name => decode(await getBuffer(name))
  const loadBlob = name => map.get(name)
  const getSize = name => map.get(name)?.size ?? 0
  return { loadText, loadBlob, getSize }
}

const isCBZ = ({ name, type }) =>
  type === 'application/vnd.comicbook+zip' || name.endsWith('.cbz')

const isFB2 = ({ name, type }) =>
  type === 'application/x-fictionbook+xml' || name.endsWith('.fb2')

const isFBZ = ({ name, type }) =>
  type === 'application/x-zip-compressed-fb2'
  || name.endsWith('.fb2.zip') || name.endsWith('.fbz')

const loadBook = async file => {
  const epubOptions = {
    importing,
    inspect: importing && urlParams.get('inspectDocumentOnImport') === 'true',
    mode: readingRules?.epubTocMode,
    language: readingRules?.epubTocLanguage,
  }
  let book
  if (typeof file === 'string') {
    isPdf = true
    const { makePDF } = await import('./pdf.js')
    book = await makePDF(file, { metadataOnly: importing, readerPlatform: style?.readerPlatform, compact: style?.inkLite === true })
  }
  else if (file.isDirectory) {
    const loader = await makeDirectoryLoader(file)
    const { EPUB } = await import('./epub.js')
    book = await new EPUB(loader).init(epubOptions)
  }
  else if (!file.size) throw new Error('File not found')
  else if (await isZip(file)) {
    const loader = await makeZipLoader(file)
    if (isCBZ(file)) {
      const { makeComicBook } = await import('./comic-book.js')
      book = makeComicBook(loader, file)
    } else if (isFBZ(file)) {
      const { makeFB2 } = await import('./fb2.js')
      const { entries } = loader
      const entry = entries.find(entry => entry.filename.endsWith('.fb2'))
      const blob = await loader.loadBlob((entry ?? entries[0]).filename)
      book = await makeFB2(blob)
    } else {
      book = await new EPUB(loader).init(epubOptions)
    }
  }
  else if (await isPDF(file)) {
    isPdf = true;
    const { makePDF } = await import('./pdf.js')
    book = await makePDF(file)
  }
  else {
    const { isMOBI, MOBI } = await import('./mobi.js')
    if (await isMOBI(file)) {
      const fflate = await import('./vendor/fflate.js')
      book = await new MOBI({ unzlib: fflate.unzlibSync }).open(file)
    } else if (isFB2(file)) {
      const { makeFB2 } = await import('./fb2.js')
      book = await makeFB2(file)
    }
  }
  if (!book) throw new Error('File type not supported')
  return book
}

const getView = async file => {
  const book = await loadBook(file)
  const view = document.createElement('foliate-view')
  document.body.append(view)
  await view.open(book)
  return view
}

const getCSS = ({ fontSize,
  fontName,
  fontPath,
  englishFontName,
  englishFontPath,
  fontWeight,
  simulateBold,
  letterSpacing,
  spacing,
  textIndent,
  paragraphSpacing,
  fontColor,
  backgroundColor,
  justify,
  textAlign,
  hyphenate,
  writingMode,
  verticalRedFrame,
  ignoreBlankParagraphs,
  publisherFontScale,
  backgroundImage,
  flow,
  customCSS,
  customCSSEnabled,
  useBookStyles,
  headingFontSize,
  codeHighlightTheme,
  eInkMode,
  eInkDisableAnimations
}, { nativeHyphens = false } = {}) => {

  const { faces: fontFaces, family: fontFamily } = readerFontCSS({
    fontName, fontPath, englishFontName, englishFontPath,
  })
  const requestedLineHeight = Number(spacing)
  const lineHeight = Number.isFinite(requestedLineHeight)
    ? Math.max(1, requestedLineHeight) : 1.8
  const prose = ['p', 'li', 'blockquote', 'dd',
    (globalThis.CSS?.supports?.('selector(:has(*))') ?? true)
      ? 'div:not(:has(*:not(b, a, em, i, strong, u, span, modu-page-run)))'
      : 'div[data-modu-paragraph]', 'font']
  const writingModeCSS = writingMode === 'auto' ? '' : `writing-mode: ${writingMode} !important;`
  const ruled = verticalRedFrame && !useBookStyles && !isPdf
  const margin = `${paragraphSpacing / 2}em`
  const paragraphMargin = ruled ? `var(--modu-ruled-margin, ${margin})` : margin
  const defaultAlign = justify ? 'justify' : 'start'
  const autoAlign = ruled ? `var(--modu-ruled-align, ${defaultAlign})` : defaultAlign
  const readerLayout = !useBookStyles && !customCSSEnabled && !isPdf
  const alignment = textAlign === 'auto' ? defaultAlign : textAlign
  const autoHyphenate = hyphenate && readerLayout && !writingMode?.startsWith('vertical') &&
    alignment === 'justify'

  // Background images are rendered by the paginator layer so blur/opacity
  // controls apply consistently across the whole reading surface.
  const backgroundImageCSS = 'background: none !important;'


  // Some CSS selectors are inspired by https://github.com/readest/foliate-js
  return `
    @namespace epub "http://www.idpf.org/2007/ops";
    ${fontFaces}

    ${readerSelectionCSS({ pdf: isPdf })}
    ${ignoreBlankParagraphs ? '[data-modu-blank-paragraph] { display: none !important; }' : ''}
    html[data-modu-parallel-translation] [data-modu-translation-pair] {
        display: grid !important;
        direction: ltr !important;
        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
        column-gap: 1.4em;
        align-items: start;
        overflow-wrap: break-word;
    }
    html[data-modu-parallel-translation] [data-modu-translation-pair] > .translated-text {
        grid-column: 2;
        grid-row: 1;
        margin-top: 0 !important;
    }
    html[data-modu-parallel-translation] [data-modu-translation-pair] > modu-translation-source {
        grid-column: 1;
        grid-row: 1;
    }
    ${ruled ? `
    html[data-modu-vertical-text] { --modu-ruled-margin: 0em; --modu-ruled-align: start; }
    html[data-modu-vertical-text] [data-modu-ruled-prose] {
        padding-block: 0 !important;
        margin-block: 0 !important;
        line-height: ${lineHeight} !important;
    }
    html[data-modu-vertical-text] [data-modu-ruled-spacer] { display: none !important; }
    ` : ''}

    html {
        --modu-align-pages: ${readerLayout ? 1 : 0};
        --modu-english-hyphens: ${autoHyphenate ? 1 : 0};
        ${publisherFontScale ? `--modu-publisher-font-scale: ${publisherFontScale};` : ''}
        ${writingModeCSS}
        color: var(--modu-reader-font-color, ${fontColor}) !important;
        ${backgroundImageCSS}
        background-color: transparent !important;
        ${useBookStyles ? '' : `letter-spacing: ${letterSpacing}px;`}
        ${useBookStyles ? '' : `font-size: ${fontSize}em;`}
        ${useBookStyles ? '' : `line-height: ${lineHeight} !important;`}
        orphans: 1;  
        widows: 1;
    }

    body {
        background: none !important;
        background-color: transparent;
        padding: 0;
    }

    body > div:only-of-type,
    body > div:only-of-type > div:only-of-type {
        overflow: visible !important;
    }

    img, svg {
        // height: auto !important;
        // width: auto !important;
        object-fit: contain !important;
        break-inside: avoid !important;
        box-sizing: border-box !important;
        font-size: initial !important;
        // height: initial !important;
        // width: initial !important;
    }

    a:link {
        color: ${eInkMode === true ? '#000' : 'rgb(167, 96, 52)'} !important;
        ${eInkMode === true ? 'text-decoration: underline solid black !important;' : ''}
    }
    
    img[data-modu-inline-image] {
        font-size: inherit !important;
    }

    * {
        ${fontFamily}
    }

    ${readerFontWeightCSS({ fontWeight, simulateBold, useBookStyles, pdf: isPdf })}

    /* Publisher spans/headings can override the paragraph's inherited color. */
    ${useBookStyles || isPdf ? '' : `
    ${(globalThis.CSS?.supports?.('selector(:where(*))') ?? true) ? 'body :is(h1, h2, h3, h4, h5, h6, span, b, strong, em, i, u, small, cite, q, sup, sub):not(:where(a *, svg *, pre *, code *))' : 'body [data-modu-reader-color]'} {
        color: var(--modu-reader-font-color, ${fontColor}) !important;
    }
    `}

    ${useBookStyles ? '' : `
    h1 { 
        font-size: calc(2em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    h2 { 
        font-size: calc(1.5em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    h3 { 
        font-size: calc(1.17em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    h4 { 
        font-size: calc(1em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    h5 { 
        font-size: calc(0.83em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    h6 { 
        font-size: calc(0.67em * ${headingFontSize}) !important; 
        line-height: ${lineHeight} !important;
    }
    `}

    ${prose.join(', ')} {
        color: var(--modu-reader-font-color, ${fontColor}) !important;
        ${useBookStyles ? '' : `line-height: ${lineHeight} !important;`}
        ${useBookStyles ? '' : `text-align: ${textAlign === 'auto' ? autoAlign : textAlign};`}
        ${useBookStyles || textIndent < 0 ? '' : 'text-indent: ' + textIndent + 'em !important;'}
        ${nativeHyphens ? `
        -webkit-hyphens: auto;
        hyphens: auto;
        -webkit-hyphenate-limit-before: 3;
        -webkit-hyphenate-limit-after: 2;
        -webkit-hyphenate-limit-lines: 2;
        ` : useBookStyles ? '' : '-webkit-hyphens: manual; hyphens: manual;'}
        hanging-punctuation: allow-end last;
        ${useBookStyles ? '' : 'widows: 1; orphans: 1;'}
        ${useBookStyles ? '' : `margin-block-start: ${paragraphMargin} !important;`}
        ${useBookStyles ? '' : `margin-block-end: ${paragraphMargin} !important;`}
    }

    ${autoHyphenate ? `
    modu-page-run[data-modu-hyphen] {
        -webkit-hyphens: auto;
        hyphens: auto;
        hyphenate-limit-chars: 10 4 4;
        -webkit-hyphenate-limit-before: 4;
        -webkit-hyphenate-limit-after: 4;
    }
    ` : ''}

    ${useBookStyles || isPdf ? '' : `
    ${(globalThis.CSS?.supports?.('selector(:where(*))') ?? true) ? 'body :is(span, b, strong, em, i, u, small, cite, q, font):not(:where(table *, pre *, code *, ruby *, math *, svg *, sup *, sub *))' : 'body [data-modu-reader-line-height]'} {
        line-height: inherit !important;
    }
    `}

    .anx-text-center,
    [align="center"],
    [style*="text-align: center"],
    [style*="text-align:center"] {
        text-indent: 0 !important;
    }


    /*  Paragraphs containing only an image — don't change */
    [data-modu-image-paragraph] {
        text-indent: initial !important;
        font-size: initial !important;
        height: initial !important;
        width: initial !important;
    }

    /*  Paragraphs inside list items — prevent double indentation */
    li > p,
    ol > p,
    ul > p {
        text-indent: 0 !important;
    }
        
    /* prevent the above from overriding the align attribute */
    [align="left"] { text-align: left; }
    [align="right"] { text-align: right; }
    [align="center"] { text-align: center; }
    [align="justify"] { text-align: justify; }

    /* Code highlighting styles */
    pre {
        white-space: pre-wrap !important;
        background: rgba(128, 128, 128, 0.1) !important;
        border-radius: 6px !important;
        padding: 1em !important;
        overflow: visible !important;
        font-family: 'Consolas', 'Monaco', 'Courier New', monospace !important;
        font-size: 0.9em !important;
        line-height: 1.5 !important;
        margin: 0.5em 0 !important;
        /* Allow code blocks to be split across columns/pages in WebKit */
        break-inside: auto !important;
        page-break-inside: auto !important;
        -webkit-column-break-inside: auto !important;
        /* Force block formatting context to allow proper column breaks */
        display: block !important;
        /* Remove any max-height constraints */
        max-height: none !important;
        height: auto !important;
    }
    
    /* Individual lines within code can break across columns */
    pre code {
        display: block !important;
        break-inside: auto !important;
        page-break-inside: auto !important;
        -webkit-column-break-inside: auto !important;
        overflow: visible !important;
        max-height: none !important;
        height: auto !important;
        white-space: pre-wrap !important;
    }
    
    /* Line wrapper for Safari column breaking */
    .anx-code-line {
        display: block !important;
        break-inside: avoid !important;
        page-break-inside: avoid !important;
        -webkit-column-break-inside: avoid !important;
    }
    
    code {
        font-family: 'Consolas', 'Monaco', 'Courier New', monospace !important;
        font-size: 0.9em !important;
        background: rgba(128, 128, 128, 0.15) !important;
        padding: 0.2em 0.4em !important;
        border-radius: 3px !important;
    }
    
    pre > code {
        background: transparent !important;
        padding: 0 !important;
        border-radius: 0 !important;
        font-size: 1em !important;
    }
    
    aside[epub|type~="endnote"],
    aside[epub|type~="footnote"],
    aside[epub|type~="note"],
    aside[epub|type~="rearnote"] {
        display: none;
    }
    
    ${customCSSEnabled && customCSS ? customCSS : ''}
    ${eInkMode === true && eInkDisableAnimations !== false ? reducedReaderMotionCSS : ''}
    ${eInkMode === true && !isPdf ? `
    body, ${(globalThis.CSS?.supports?.('selector(:where(*))') ?? true) ? 'body *:not(:where(svg, svg *, img, canvas, video))' : 'body [data-modu-eink-color]'} {
        color: var(--modu-reader-font-color, ${fontColor}) !important;
    }
    ` : ''}
`}

const fixHeadingColor = (themeColor) => {
  const headings = document.querySelectorAll('h1, h2, h3, h4, h5, h6')
  const blackPatterns = [
    /^#000000?$/i,
    /^rgb\(\s*0\s*,\s*0\s*,\s*0\s*\)$/i,
    /^rgba\(\s*0\s*,\s*0\s*,\s*0\s*,\s*1\s*\)$/i,
    /^black$/i
  ]
  
  headings.forEach(heading => {
    const style = window.getComputedStyle(heading)
    const color = style.color
    
    const isBlack = blackPatterns.some(pattern => pattern.test(color.trim()))
    
    if (isBlack) {
      heading.style.setProperty('color', themeColor, 'important')
    }
  })
}

const convertChineseHandler = (mode, doc) => {
  console.log('convertChinese', mode)
  const zh_s = '皑蔼碍爱翱袄奥坝罢摆败颁办绊帮绑镑谤剥饱宝报鲍辈贝钡狈备惫绷笔毕毙闭边编贬变辩辫鳖瘪濒滨宾摈饼拨钵铂驳卜补参蚕残惭惨灿苍舱仓沧厕侧册测层诧搀掺蝉馋谗缠铲产阐颤场尝长偿肠厂畅钞车彻尘陈衬撑称惩诚骋痴迟驰耻齿炽冲虫宠畴踌筹绸丑橱厨锄雏础储触处传疮闯创锤纯绰辞词赐聪葱囱从丛凑窜错达带贷担单郸掸胆惮诞弹当挡党荡档捣岛祷导盗灯邓敌涤递缔点垫电淀钓调迭谍叠钉顶锭订东动栋冻斗犊独读赌镀锻断缎兑队对吨顿钝夺鹅额讹恶饿儿尔饵贰发罚阀珐矾钒烦范贩饭访纺飞废费纷坟奋愤粪丰枫锋风疯冯缝讽凤肤辐抚辅赋复负讣妇缚该钙盖干赶秆赣冈刚钢纲岗皋镐搁鸽阁铬个给龚宫巩贡钩沟构购够蛊顾剐关观馆惯贯广规硅归龟闺轨诡柜贵刽辊滚锅国过骇韩汉阂鹤贺横轰鸿红后壶护沪户哗华画划话怀坏欢环还缓换唤痪焕涣黄谎挥辉毁贿秽会烩汇讳诲绘荤浑伙获货祸击机积饥讥鸡绩缉极辑级挤几蓟剂济计记际继纪夹荚颊贾钾价驾歼监坚笺间艰缄茧检碱硷拣捡简俭减荐槛鉴践贱见键舰剑饯渐溅涧浆蒋桨奖讲酱胶浇骄娇搅铰矫侥脚饺缴绞轿较秸阶节茎惊经颈静镜径痉竞净纠厩旧驹举据锯惧剧鹃绢杰洁结诫届紧锦仅谨进晋烬尽劲荆觉决诀绝钧军骏开凯颗壳课垦恳抠库裤夸块侩宽矿旷况亏岿窥馈溃扩阔蜡腊莱来赖蓝栏拦篮阑兰澜谰揽览懒缆烂滥捞劳涝乐镭垒类泪篱离里鲤礼丽厉励砾历沥隶俩联莲连镰怜涟帘敛脸链恋炼练粮凉两辆谅疗辽镣猎临邻鳞凛赁龄铃凌灵岭领馏刘龙聋咙笼垄拢陇楼娄搂篓芦卢颅庐炉掳卤虏鲁赂禄录陆驴吕铝侣屡缕虑滤绿峦挛孪滦乱抡轮伦仑沦纶论萝罗逻锣箩骡骆络妈玛码蚂马骂吗买麦卖迈脉瞒馒蛮满谩猫锚铆贸么霉没镁门闷们锰梦谜弥觅绵缅庙灭悯闽鸣铭谬谋亩钠纳难挠脑恼闹馁腻撵捻酿鸟聂啮镊镍柠狞宁拧泞钮纽脓浓农疟诺欧鸥殴呕沤盘庞国爱赔喷鹏骗飘频贫苹凭评泼颇扑铺朴谱脐齐骑岂启气弃讫牵扦钎铅迁签谦钱钳潜浅谴堑枪呛墙蔷强抢锹桥乔侨翘窍窃钦亲轻氢倾顷请庆琼穷趋区躯驱龋颧权劝却鹊让饶扰绕热韧认纫荣绒软锐闰润洒萨鳃赛伞丧骚扫涩杀纱筛晒闪陕赡缮伤赏烧绍赊摄慑设绅审婶肾渗声绳胜圣师狮湿诗尸时蚀实识驶势释饰视试寿兽枢输书赎属术树竖数帅双谁税顺说硕烁丝饲耸怂颂讼诵擞苏诉肃虽绥岁孙损笋缩琐锁獭挞抬摊贪瘫滩坛谭谈叹汤烫涛绦腾誊锑题体屉条贴铁厅听烃铜统头图涂团颓蜕脱鸵驮驼椭洼袜弯湾顽万网韦违围为潍维苇伟伪纬谓卫温闻纹稳问瓮挝蜗涡窝呜钨乌诬无芜吴坞雾务误锡牺袭习铣戏细虾辖峡侠狭厦锨鲜纤咸贤衔闲显险现献县馅羡宪线厢镶乡详响项萧销晓啸蝎协挟携胁谐写泻谢锌衅兴汹锈绣虚嘘须许绪续轩悬选癣绚学勋询寻驯训讯逊压鸦鸭哑亚讶阉烟盐严颜阎艳厌砚彦谚验鸯杨扬疡阳痒养样瑶摇尧遥窑谣药爷页业叶医铱颐遗仪彝蚁艺亿忆义诣议谊译异绎荫阴银饮樱婴鹰应缨莹萤营荧蝇颖哟拥佣痈踊咏涌优忧邮铀犹游诱舆鱼渔娱与屿语吁御狱誉预驭鸳渊辕园员圆缘远愿约跃钥岳粤悦阅云郧匀陨运蕴酝晕韵杂灾载攒暂赞赃脏凿枣灶责择则泽贼赠扎札轧铡闸诈斋债毡盏斩辗崭栈战绽张涨帐账胀赵蛰辙锗这贞针侦诊镇阵挣睁狰帧郑证织职执纸挚掷帜质钟终种肿众诌轴皱昼骤猪诸诛烛瞩嘱贮铸筑驻专砖转赚桩庄装妆壮状锥赘坠缀谆浊兹资渍踪综总纵邹诅组钻致钟么为只凶准启板里雳余链泄';
  const zh_t = '皚藹礙愛翺襖奧壩罷擺敗頒辦絆幫綁鎊謗剝飽寶報鮑輩貝鋇狽備憊繃筆畢斃閉邊編貶變辯辮鼈癟瀕濱賓擯餅撥缽鉑駁蔔補參蠶殘慚慘燦蒼艙倉滄廁側冊測層詫攙摻蟬饞讒纏鏟産闡顫場嘗長償腸廠暢鈔車徹塵陳襯撐稱懲誠騁癡遲馳恥齒熾沖蟲寵疇躊籌綢醜櫥廚鋤雛礎儲觸處傳瘡闖創錘純綽辭詞賜聰蔥囪從叢湊竄錯達帶貸擔單鄲撣膽憚誕彈當擋黨蕩檔搗島禱導盜燈鄧敵滌遞締點墊電澱釣調叠諜疊釘頂錠訂東動棟凍鬥犢獨讀賭鍍鍛斷緞兌隊對噸頓鈍奪鵝額訛惡餓兒爾餌貳發罰閥琺礬釩煩範販飯訪紡飛廢費紛墳奮憤糞豐楓鋒風瘋馮縫諷鳳膚輻撫輔賦複負訃婦縛該鈣蓋幹趕稈贛岡剛鋼綱崗臯鎬擱鴿閣鉻個給龔宮鞏貢鈎溝構購夠蠱顧剮關觀館慣貫廣規矽歸龜閨軌詭櫃貴劊輥滾鍋國過駭韓漢閡鶴賀橫轟鴻紅後壺護滬戶嘩華畫劃話懷壞歡環還緩換喚瘓煥渙黃謊揮輝毀賄穢會燴彙諱誨繪葷渾夥獲貨禍擊機積饑譏雞績緝極輯級擠幾薊劑濟計記際繼紀夾莢頰賈鉀價駕殲監堅箋間艱緘繭檢堿鹼揀撿簡儉減薦檻鑒踐賤見鍵艦劍餞漸濺澗漿蔣槳獎講醬膠澆驕嬌攪鉸矯僥腳餃繳絞轎較稭階節莖驚經頸靜鏡徑痙競淨糾廄舊駒舉據鋸懼劇鵑絹傑潔結誡屆緊錦僅謹進晉燼盡勁荊覺決訣絕鈞軍駿開凱顆殼課墾懇摳庫褲誇塊儈寬礦曠況虧巋窺饋潰擴闊蠟臘萊來賴藍欄攔籃闌蘭瀾讕攬覽懶纜爛濫撈勞澇樂鐳壘類淚籬離裏鯉禮麗厲勵礫曆瀝隸倆聯蓮連鐮憐漣簾斂臉鏈戀煉練糧涼兩輛諒療遼鐐獵臨鄰鱗凜賃齡鈴淩靈嶺領餾劉龍聾嚨籠壟攏隴樓婁摟簍蘆盧顱廬爐擄鹵虜魯賂祿錄陸驢呂鋁侶屢縷慮濾綠巒攣孿灤亂掄輪倫侖淪綸論蘿羅邏鑼籮騾駱絡媽瑪碼螞馬罵嗎買麥賣邁脈瞞饅蠻滿謾貓錨鉚貿麽黴沒鎂門悶們錳夢謎彌覓綿緬廟滅憫閩鳴銘謬謀畝鈉納難撓腦惱鬧餒膩攆撚釀鳥聶齧鑷鎳檸獰甯擰濘鈕紐膿濃農瘧諾歐鷗毆嘔漚盤龐國愛賠噴鵬騙飄頻貧蘋憑評潑頗撲鋪樸譜臍齊騎豈啓氣棄訖牽扡釺鉛遷簽謙錢鉗潛淺譴塹槍嗆牆薔強搶鍬橋喬僑翹竅竊欽親輕氫傾頃請慶瓊窮趨區軀驅齲顴權勸卻鵲讓饒擾繞熱韌認紉榮絨軟銳閏潤灑薩鰓賽傘喪騷掃澀殺紗篩曬閃陝贍繕傷賞燒紹賒攝懾設紳審嬸腎滲聲繩勝聖師獅濕詩屍時蝕實識駛勢釋飾視試壽獸樞輸書贖屬術樹豎數帥雙誰稅順說碩爍絲飼聳慫頌訟誦擻蘇訴肅雖綏歲孫損筍縮瑣鎖獺撻擡攤貪癱灘壇譚談歎湯燙濤縧騰謄銻題體屜條貼鐵廳聽烴銅統頭圖塗團頹蛻脫鴕馱駝橢窪襪彎灣頑萬網韋違圍爲濰維葦偉僞緯謂衛溫聞紋穩問甕撾蝸渦窩嗚鎢烏誣無蕪吳塢霧務誤錫犧襲習銑戲細蝦轄峽俠狹廈鍁鮮纖鹹賢銜閑顯險現獻縣餡羨憲線廂鑲鄉詳響項蕭銷曉嘯蠍協挾攜脅諧寫瀉謝鋅釁興洶鏽繡虛噓須許緒續軒懸選癬絢學勳詢尋馴訓訊遜壓鴉鴨啞亞訝閹煙鹽嚴顔閻豔厭硯彥諺驗鴦楊揚瘍陽癢養樣瑤搖堯遙窯謠藥爺頁業葉醫銥頤遺儀彜蟻藝億憶義詣議誼譯異繹蔭陰銀飲櫻嬰鷹應纓瑩螢營熒蠅穎喲擁傭癰踴詠湧優憂郵鈾猶遊誘輿魚漁娛與嶼語籲禦獄譽預馭鴛淵轅園員圓緣遠願約躍鑰嶽粵悅閱雲鄖勻隕運蘊醞暈韻雜災載攢暫贊贓髒鑿棗竈責擇則澤賊贈紮劄軋鍘閘詐齋債氈盞斬輾嶄棧戰綻張漲帳賬脹趙蟄轍鍺這貞針偵診鎮陣掙睜猙幀鄭證織職執紙摯擲幟質鍾終種腫衆謅軸皺晝驟豬諸誅燭矚囑貯鑄築駐專磚轉賺樁莊裝妝壯狀錐贅墜綴諄濁茲資漬蹤綜總縱鄒詛組鑽緻鐘麼為隻兇準啟闆裡靂餘鍊洩';

  const from = mode === 's2t' ? zh_s : zh_t
  const to = mode === 's2t' ? zh_t : zh_s




  const convertTextNode = (node, from, to) => {
    if (node.nodeType === Node.TEXT_NODE) {
      node.textContent = node.textContent.replace(/[\u4e00-\u9fa5]/g, (match) => {
        return to[from.indexOf(match)] ?? match
      });
    } else {
      node.childNodes.forEach(child => convertTextNode(child, from, to));
    }
  };

  doc.body.childNodes.forEach(node => {
    convertTextNode(node, from, to);
  });
}

const bionicReadingHandler = (doc) => {

  return;

};


const readingFeaturesDocHandler = (doc) => {
  if (readingRules.convertChineseMode !== 'none') {
    convertChineseHandler(readingRules.convertChineseMode, doc)
  }
  if (readingRules.bionicReadingMode) {
    bionicReadingHandler(doc)
  }

  // handle text indent and center alignment
  if (style.textIndent > 0) {
    const elements = doc.querySelectorAll('p, div, li, blockquote, dd, font')
    elements.forEach(el => {
      const computedStyle = window.getComputedStyle(el)
      if (computedStyle.textAlign === 'center') {
        el.classList.add('anx-text-center')
      }
    })
  }

  // handle vertical writing mode, replace “”‘’ with 『』「」
  if (style.writingMode.startsWith('vertical') || reader.view.renderer.writingMode?.startsWith('vertical')) {
    const replaceQuotes = (node) => {
      if (node.nodeType === Node.TEXT_NODE) {
        node.textContent = node.textContent
          .replace(/“/g, '『')
          .replace(/”/g, '』')
          .replace(/‘/g, '「')
          .replace(/’/g, '」');
      } else {
        node.childNodes.forEach(child => replaceQuotes(child));
      }
    };
    doc.body.childNodes.forEach(node => {
      replaceQuotes(node);
    });
  }
}


const footnoteDialog = document.getElementById('footnote-dialog')
const footnoteBackdrop = document.getElementById('footnote-backdrop')
let footnoteSizing = null
footnoteDialog.style.display = 'none'
const closeFootnote = () => {
  footnoteSizing?.destroy()
  footnoteSizing = null
  footnoteDialog.style.display = 'none'
  footnoteBackdrop.hidden = true
  reader.closeFootnote()
  delete globalThis.footnoteSelection
  callFlutter("onFootnoteClose")
}
footnoteBackdrop.addEventListener('click', closeFootnote)

const replaceFootnote = (view, sourceFontSize) => {
  footnoteSizing?.destroy()
  footnoteSizing = null
  delete globalThis.footnoteSelection
  clearSelection()
  const footnoteMain = footnoteDialog.querySelector('main')
  footnoteMain.textContent = ''
  footnoteMain.append(view)

  view.addEventListener('load', (e) => {
    const { doc, index } = e.detail
    globalThis.footnoteSelection = () => handleSelection(view, doc, index)
    setSelectionHandler(view, doc, index)
    // convertChineseHandler(convertChineseMode, doc)
    readingFeaturesDocHandler(doc)
    doc.__isFootNote = true


  })

  const { renderer } = view
  renderer.setAttribute('footnote', '')
  renderer.setAttribute('flow', 'scrolled')
  renderer.setAttribute('gap', '5%')
  renderer.setAttribute('top-margin', '0px')
  renderer.setAttribute('bottom-margin', '0px')
  const footNoteStyle = {
    fontSize: footnoteFontSize(style.fontSize),
    eInkMode: style.eInkMode,
    eInkDisableAnimations: style.eInkDisableAnimations,
    fontName: style.fontName,
    fontPath: style.fontPath,
    englishFontName: style.englishFontName,
    englishFontPath: style.englishFontPath,
    letterSpacing: style.letterSpacing,
    spacing: style.spacing,
    textIndent: style.textIndent,
    fontColor: style.fontColor,
    backgroundColor: 'transparent',
    justify: true,
    textAlign: style.textAlign,
    customCSS: style.customCSS,
    customCSSEnabled: style.customCSSEnabled,
    writingMode: style.writingMode,
    useBookStyles: style.useBookStyles,
    headingFontSize: style.headingFontSize,
  }
  // Use source paragraph CSS pixels when available. Preference em size is
  // only a fallback for a reference without a measurable source document.
  const noteSizePx = sourceFontSize > 0
    ? sourceFontSize * .8 : footNoteStyle.fontSize * 16
  const css = getCSS(footNoteStyle, { nativeHyphens: true }) + `
    html { font-size: ${noteSizePx}px !important; }
  `
  renderer.setStyles(css + footnoteLayoutCSS)
  footnoteDialog.classList.toggle('eink', style.eInkMode === true)
  footnoteDialog.style.backgroundColor = style.eInkMode === true
    ? '#fff' : style.backgroundColor.slice(0, 7) + '33'
}

class Reader {
  annotations = new Map()
  annotationsByValue = new Map()
  quickMarkQueue = Promise.resolve()
  #footnoteHandler = new FootnoteHandler()
  #doc
  #index
  #originalContent
  #originalByDocument = new WeakMap()
  #bookMarkExists = false
  #upTriggered = false
  #bookmarkInfo = {
    exists: false,
    cfi: null,
    id: null,
  }
  #ignoreBookmarkGesture = false
  constructor() {
    this.#footnoteHandler.addEventListener('before-render', e => {
      const { view, sourceFontSize } = e.detail
      this.setView(view)
      replaceFootnote(view, sourceFontSize)
    })
    this.#footnoteHandler.addEventListener('render', e => {
      const { doc, sourceFontSize, sourceElement } = e.detail
      applyFootnoteTypography(doc, sourceFontSize > 0
        ? sourceFontSize : footnoteFontSize(style.fontSize) * 16 / .8, style.eInkMode === true)
      footnoteSizing?.destroy()
      footnoteSizing = attachFootnoteSizing(footnoteDialog, doc, {
        desktop: style.desktopPageInput === true,
        sourceElement,
      })
      footnoteBackdrop.hidden = false
    })
    this.#originalContent = null
  }
  async open(file, cfi) {
    this.view = await getView(file, cfi)

    if (importing) return
    this.view.ttsBackground = this.ttsBackground === true
    this.view.disableSpeechHighlight = style?.inkLite === true

    this.view.addEventListener('chapter-state', ({ detail }) => {
      void callFlutter('onReaderChapterState', detail).catch(() => {})
      if (detail.state === 'ready')
        for (const { doc } of this.view.renderer.getContents?.() ?? []) updateCustomHighlights(doc)
    })

    this.installDesktopInput(document)
    this.view.addEventListener('before-navigation', () => autoScroll.stop('navigation'))

    this.view.addEventListener('load', this.#onLoad.bind(this))
    this.view.addEventListener('activate', ({ detail: { doc, index } }) => {
      this.#doc = doc
      this.#index = index
      this.#saveOriginalContent()
      updateCustomHighlights(doc)
    })
    this.view.addEventListener('relocate', this.#onRelocate.bind(this))
    let lastTtsChapter = null
    this.view.addEventListener('tts-chapter', ({ detail }) => {
      const key = JSON.stringify([detail.index, detail.chapterTitle])
      if (lastTtsChapter === key) return
      lastTtsChapter = key
      void callFlutter('onTtsChapter', { chapterTitle: detail.chapterTitle })
        .catch(() => {})
    })
    this.view.addEventListener('tts-progress', ({ detail }) => {
      if (Number.isFinite(detail.fraction))
        void callFlutter('onTtsProgress', { cfi: detail.cfi, percentage: detail.fraction })
          .catch(() => {});
    })
    this.view.addEventListener('click-view', this.#onClickView.bind(this))
    this.view.addEventListener('document-menu', () => window.pullUp())
    this.view.addEventListener('doctouchstart', this.#onTouchStart.bind(this))
    this.view.addEventListener('doctouchmove', this.#onTouchMove.bind(this))
    this.view.addEventListener('doctouchend', this.#onTouchEnd.bind(this))

    setStyle()
    this.setView(this.view)
    const settings = await callFlutter('onPdfReadingSettings')
    const documentMode = resolveDocumentReadingMode(this.view.book, settings?.mode)
    this.view.scannedImageDocument = documentMode === 'image-epub'
    if (documentMode === 'image-epub') {
      await this.view.setImageReading(true, {...settings,cfi,
        layout:settings?.enabled ? settings.layout : {version:1,pages:{}}}, () => setStyle())
    }
    if (documentMode === 'pdf') {
      this.view.renderer.setPdfPageViews?.(settings?.pageViews)
      if (settings?.view) {
        try { this.view.renderer.setPdfView(settings.view) } catch (_) { /* ignore invalid saved view */ }
      }
      if (settings?.layout) await this.view.renderer.setPdfLayout(
        settings.enabled ? settings.layout : {version:1,pages:{}},
        true, settings.cfi === cfi ? settings.position : null)
    }
    // init owns initial navigation. A second, unawaited next() can skip the
    // first spread (and race with the first iframe load) in fixed-layout books.
    // The parsed TOC is usable even if restoring the first chapter fails.
    onSetToc()
    if (!this.view.imageReading) await this.view.init({ lastLocation: cfi })
    else this.view.history.clear(this.view.lastLocation?.cfi ?? cfi)

    document.documentElement.style.backgroundColor = style.backgroundColor
  }

  setView(view) {
    view.prepareTtsDocument = doc => applyTextFilters(doc, style.customTextFilters ?? [])
    view.prepareTranslationDocument = doc => {
      readingFeaturesDocHandler(doc)
      applyTextFilters(doc, style.customTextFilters ?? [])
      if (style.codeHighlightTheme && style.codeHighlightTheme !== 'off')
        applyCodeHighlighting(style.codeHighlightTheme, doc)
    }
    // Footnote selections belong to another document and must not target the
    // main book's annotations, even when their local CFI paths look alike.
    view.getSelectionAnnotationIds = cfi => view === this.view
      ? selectionAnnotationIds(cfi, this.annotationsByValue.values()) : []
    view.addEventListener('create-overlay', e => {
      const { index } = e.detail
      const list = this.annotations.get(index)
      if (list) for (const annotation of list)
        this.view.addAnnotation(annotation)
      
      // Apply code highlighting to newly created overlay content
      if (style && style.codeHighlightTheme && style.codeHighlightTheme !== 'off') {
        // Get the document from the overlayer
        const overlayerObj = view.renderer?.getContents()?.find(x => x.index === index && x.overlayer)
        if (overlayerObj && overlayerObj.doc) {
          applyCodeHighlighting(style.codeHighlightTheme, overlayerObj.doc)
        }
      }
    })

    view.addEventListener('draw-annotation', e => {
      const { draw, annotation } = e.detail
      const { color, type } = annotation
      const opts = { color, writingMode: this.view.renderer.writingMode }
      if (type === 'highlight') draw(Overlayer.highlight, { ...opts })
      else if (type === 'underline') draw(Overlayer.underline, { ...opts })
      else if (type === 'squiggly') draw(Overlayer.squiggly, opts)
    })

    view.quickDeleteTarget = value => {
      if (!style.doubleClickDeleteMark || quickMarkEnabled) return
      const mark = this.annotationsByValue.get(value)
      if (mark?.id && !mark.hasReaderNote && ['highlight', 'underline', 'squiggly'].includes(mark.type))
        return mark
    }
    view.addEventListener('show-annotation', e => {
      const annotation = this.annotationsByValue.get(e.detail.value)
      const pos = getPosition(e.detail.range)
      if (window.getSelection()?.toString()) return
      const contextText = buildRangeContextText(e.detail.range)
      onAnnotationClick({ annotation, pos, contextText, quickDelete: e.detail.quickDelete === true })
    })
    view.addEventListener('external-link', e => {
      e.preventDefault()
      onExternalLink(e.detail)
    })

    view.addEventListener('link', e =>
      this.#footnoteHandler.handle(this.view.book, e)?.catch(err => {
        console.warn(err)
        this.view.goTo(e.detail.href)
      }))

    view.addEventListener('image-footnote', e =>
      this.#footnoteHandler.handleImage(e)?.catch(err => console.warn(err)))

    view.history.addEventListener('index-change', () => {
      // Inline footnotes have their own renderer/history; they must not
      // replace the main book's return controls when opening or closing.
      if (view !== this.view) return
      callFlutter('onPushState', {
        canGoBack: view.history.canGoBack,
        canGoForward: view.history.canGoForward
      })
    })
    view.addEventListener('click-image', async e => {
      if (view.scannedImageDocument) return
      try {
        const img = e.detail.img
        const image = await imageDataUrl(await fetch(img.src).then(r => r.blob()))
        const section = view.renderer?.getContents()?.find(item => item.doc === img.ownerDocument)?.index
        const ordinal = [...img.ownerDocument.querySelectorAll('img')].indexOf(img)
        this.openImageGallery(view, image, section, ordinal)
      } catch (error) { console.warn('Image preview failed', error) }
    })
  }

  openImageGallery(view, image = null, section, ordinal) {
    if (view.scannedImageDocument) return
    this.imageGallery?.close()
    const token = this.imageGalleryToken = (this.imageGalleryToken ?? 0) + 1
    this.imageGallery = image == null || (Number.isInteger(section) && ordinal >= 0)
      ? new BookImageGallery(view.book, section, ordinal) : null
    callFlutter('onImageClick', { image, token: this.imageGallery ? token : null })
  }

  closeFootnote() {
    this.#footnoteHandler.close()
  }

  async renderAnnotation(annotations) {
    const annos = annotations ?? allAnnotations ?? []
    for (const anno of annos) {
      const { value, type, color, note } = anno
      const annotation = {
        id: anno.id,
        value,
        type,
        color,
        note,
        hasReaderNote: anno.hasReaderNote !== false,
      }

      await this.addAnnotation(annotation)
    }

  }

  async replaceReadingAnnotations(annotations) {
    const work = (this.annotationRefreshWork ?? Promise.resolve()).then(async () => {
      // Remove visual overlays only. removeAnnotation() also performs bookmark
      // actions and must not be used to apply remote deletions to the display.
      for (const annotation of this.annotationsByValue.values()) {
        if (annotation.type !== 'bookmark') await this.view.addAnnotation(annotation, true)
      }
      this.annotations.clear()
      this.annotationsByValue.clear()
      await this.renderAnnotation(annotations)
      this.#checkCurrentPageBookmark()
    })
    this.annotationRefreshWork = work.catch(() => {})
    return work
  }

  showContextMenu() {
    return handleSelection(this.view, this.#doc, this.#index)
  }

  addAnnotation(annotation) {
    const { value } = annotation
    const spineCode = (parseInt(value.split('/')[2], 10) - 2) / 2

    // A color/type change replaces the same mark; it must not leave another
    // copy that create-overlay can paint again after the mark was deleted.
    const bookmark = annotation.type === 'bookmark'
    const list = (this.annotations.get(spineCode) ?? [])
      .filter(item => item.value !== value || (item.type === 'bookmark') !== bookmark)
    list.push(annotation)
    this.annotations.set(spineCode, list)

    this.annotationsByValue.set(bookmark ? 'bookmark:' + value : value, annotation)

    if (annotation.type === 'bookmark') {
      if (this.#checkBookmark(annotation)) {
        this.#showBookmarkIcon(60)
        this.#bookmarkInfo = {
          exists: true,
          cfi: annotation.value,
          id: annotation.id,
        }
      }
    } else {
      return this.view.addAnnotation(annotation)
    }

  }

  #checkCurrentPageBookmark() {
    const spineCode = this.#index
    const list = this.annotations.get(spineCode)
    let found = false
    let bookmark = null
    if (list) {
      for (const bm of list) {
        if (bm.type === 'bookmark') {
          found = this.#checkBookmark(bm) ? true : found
          if (found) {
            bookmark = bm
            this.#showBookmarkIcon(60)
            break
          }
        }
      }
    }

    this.#bookmarkInfo = {
      exists: found,
      cfi: found ? bookmark.value : null,
      id: found ? bookmark.id : null,
    }
    if (!found) {
      this.#hideBookmarkIcon()
    }
  }

  #checkBookmark(bookmark) {
    const currCfi = this.view.lastLocation?.cfi
    if (!currCfi) return false
    const currStart = collapse(currCfi)
    const currEnd = collapse(currCfi, true)

    const bookmarkCfi = bookmark.value
    const bookmarkStart = collapse(bookmarkCfi)

    if (currStart === currEnd) return compare(currStart, bookmarkStart) === 0
    if (compare(currStart, bookmarkStart) <= 0 &&
      compare(currEnd, bookmarkStart) > 0) {
      return true
    }
  }

  async removeAnnotation(cfi, bookmark = false) {
    const key = bookmark ? 'bookmark:' + cfi : cfi
    const annotation = this.annotationsByValue.get(key)
    if (!annotation) return
    const { value } = annotation
    const spineCode = (parseInt(value.split('/')[2], 10) - 2) / 2

    // Keep the registry on rendering failure so a retry can still locate and
    // remove the visible mark, even if its database row has already gone.
    if (!bookmark) await this.view.addAnnotation(annotation, true)
    const list = this.annotations.get(spineCode)
    if (list) {
      // Also clear duplicates created by older versions of addAnnotation.
      const remaining = list.filter(item => item.value !== value || (item.type === 'bookmark') !== bookmark)
      if (remaining.length) this.annotations.set(spineCode, remaining)
      else this.annotations.delete(spineCode)
    }

    this.annotationsByValue.delete(key)

    if (annotation.type === 'bookmark' && this.#checkBookmark(annotation)) {
      this.#hideBookmarkIcon()
      this.handleBookmark(true)
      this.#bookmarkInfo = {
        exists: false,
        cfi: null,
        id: null,
      }
    }

  }

  installDesktopInput(doc) {
    desktopInputDocuments.get(doc)?.destroy();
    const enabled = () => style.desktopPageInput === true && this.keyboardActive !== false && !window.isFootNoteOpen();
    desktopInputDocuments.set(doc, installDesktopPageInput(doc, {
      enabled,
      zoomEnabled: () => isPdf && style.desktopPageInput === true &&
        this.view.renderer.readerActive !== false && !window.isFootNoteOpen(),
      zoomModifier: () => style.desktopZoomModifier,
      onZoom: direction => callFlutter('onReaderWheelZoom', direction),
      pageWritingMode: () => this.view.renderer.scrolled ? null : this.view.renderer.writingMode,
      ctrlBrackets: () => style.keyboardShortcutTurnPage === true,
      shortcuts: () => !isPdf && this.view.renderer.vertical && !this.view.renderer.scrolled
        ? this.verticalShortcuts ?? style.verticalReaderShortcuts ?? style.readerShortcuts
        : style.readerShortcuts,
      onAction: action => callFlutter('onReaderShortcut', action),
      // Android receives remote keys through the scoped Activity bridge. Do not
      // also activate DOM keys behind a Flutter dialog or reader settings panel.
      nativeKeysEnabled: () => this.keyboardActive !== false && !window.isFootNoteOpen(),
      focusOnPointerDown: enabled,
      hasSelection: () => this.view.renderer.getContents().some(
        ({ doc: content }) => !!content.getSelection()?.toString()),
      turnPage: direction => direction > 0 ? this.view.next() : this.view.prev(),
      panArrow: key => this.view.renderer.panPdfArrow?.(key) ?? false,
    }));
  }

  turnFromKeyboard(direction) {
    const doc = this.view.renderer.getContents().find(({ doc }) => doc.hasFocus())?.doc ?? document;
    return desktopInputDocuments.get(doc)?.turnFromKeyboard(direction) ?? false;
  }

  panFromKeyboard(key) {
    const doc = this.view.renderer.getContents().find(({ doc }) => doc.hasFocus())?.doc ?? document;
    return desktopInputDocuments.get(doc)?.panFromKeyboard(key) ?? false;
  }

  actionFromKeyboard(action) {
    const doc = this.view.renderer.getContents().find(({ doc }) => doc.hasFocus())?.doc ?? document;
    return desktopInputDocuments.get(doc)?.actionFromKeyboard(action) ?? false;
  }

  #onLoad({ detail: { doc, index } }) {
    this.#doc = doc
    this.#index = index
    manga.schedule()
    this.installDesktopInput(doc)
    autoScroll.attach(doc)
    // Fixed-layout/PDF currently has no annotation overlayer. Do not claim
    // success by storing a note that cannot be shown in that renderer.
    if (!this.view.isFixedLayout && !isPdf) {
      quickMarkDocuments.get(doc)?.destroy();
      const marker = installQuickMark(doc, {
        onTap: () => callFlutter('onPullUp'),
        onError: () => callFlutter('onQuickMarkError'),
        onCommit: range => {
          const color = quickMarkColor;
          const commit = this.quickMarkQueue.then(async () => {
            if (!quickMarkEnabled) return;
            const merge = await planQuickMarkMerge(range, this.annotations.get(index) ?? [], {
              color,
              resolveRange: async cfi => {
                const resolved = await this.view.resolveCFI(cfi);
                return resolved?.index === index ? resolved.anchor(doc) : null;
              },
              getCFI: merged => this.view.getCFI(index, merged),
            });
            const result = await callFlutter('onQuickMark', {
              cfi: this.view.getCFI(index, range), text: range.toString(), merge,
            });
            // Remove old overlays only after the database transaction succeeds.
            if (!result) return;
            for (const cfi of result.replacedCfis ?? []) await this.removeAnnotation(cfi);
            const annotation = result.annotation;
            if (annotation && !this.annotationsByValue.has(annotation.value))
              await this.addAnnotation(annotation);
            if (annotation && quickMarkEnabled && quickMarkShowMenu && range.startContainer.isConnected)
              await callFlutter('onAnnotationClick', {
                annotation, quickMark: true, pos: getPosition(range),
                contextText: buildRangeContextText(range),
              });
          });
          this.quickMarkQueue = commit.catch(() => {});
          return commit;
        },
      });
      quickMarkDocuments.set(doc, marker);
      marker.setEnabled(quickMarkEnabled, quickMarkColor);
    }
    setSelectionHandler(this.view, doc, index)

    // if (!this.#originalContent) {
    // console.log('Saving original content', doc);
    // this.#originalContent = doc.cloneNode(true)
    // console.log('Original content saved', this.#originalContent);
    // }

    this.#saveOriginalContent()

    this.readingFeatures(readingRules)
    applyTextFilters(doc, style.customTextFilters ?? [])
    
    // Apply code highlighting to newly loaded content
    if (style && style.codeHighlightTheme && style.codeHighlightTheme !== 'off') {
      // console.log('Applying code highlighting to loaded document, theme:', style.codeHighlightTheme)
      applyCodeHighlighting(style.codeHighlightTheme, doc)
    }
  }

  #onRelocate({ detail }) {
    manga.schedule()
    desktopInputDocuments.get(document)?.cancel();
    for (const { doc } of this.view.renderer.getContents()) {
      desktopInputDocuments.get(doc)?.cancel();
      quickMarkDocuments.get(doc)?.cancel();
      smartSelectionDocuments.get(doc)?.cancel({ preserveActiveSelection: detail.reason === 'scroll'
        || selectionNavigationDocuments.get(doc)?.active });
    }
    const { cfi, fraction, location, tocItem, pageItem, chapterLocation, section } = detail
    const loc = pageItem
      ? `Page ${pageItem.label}`
      : `Loc ${location.current}`
    this.#checkCurrentPageBookmark()
    onRelocated({
      pdfRegion: detail.pdfRegion,
      readingAction: detail.readingAction === true,
      cfi,
      fraction,
      loc,
      tocItem,
      pageItem,
      location,
      chapterLocation,
      section,
      bookmark: this.#bookmarkInfo,
    })
  }

  #onClickView({ detail: { x, y } }) {
    const selection = this.#doc?.getSelection?.()
    if (selection && getSelectionRange(selection)) {
      return
    }

    if (this.#doc?.__anxSuppressClick) {
      this.#doc.__anxSuppressClick = false;
      return
    }

    // debounce for 200ms after selection cleared
    const lastClearedAt = this.#doc?.__anxSelectionClearedAt ?? 0
    if (lastClearedAt && Date.now() - lastClearedAt < 200) {
      return
    }

    const coordinatesX = x / window.innerWidth
    const coordinatesY = y / window.innerHeight
    onClickView(coordinatesX, coordinatesY, this.view.renderer)
  }

  get index() {
    return this.#index
  }

  #saveOriginalContent = () => {
    if (this.#originalByDocument.has(this.#doc)) {
      this.#originalContent = this.#originalByDocument.get(this.#doc)
      return
    }
    // this.#originalContent = this.#doc.cloneNode(true)

    // save original content
    this.#originalContent = [];
    const walker = document.createTreeWalker(
      this.#doc.body,
      NodeFilter.SHOW_TEXT,
      null,
      false
    );
    while (walker.nextNode()) {
      this.#originalContent.push(walker.currentNode.textContent);
    }
    this.#originalByDocument.set(this.#doc, this.#originalContent)
  }

  #restoreOriginalContent = () => {
    // this.#doc.body.innerHTML = this.#originalContent.body.innerHTML

    const walker = document.createTreeWalker(
      this.#doc.body,
      NodeFilter.SHOW_TEXT,
      null,
      false
    );
    let node;
    let index = 0;
    while (node = walker.nextNode()) {
      node.textContent = this.#originalContent[index++];
    }
  }

  readingFeatures = () => {
    applyTextFilters(this.#doc, [])
    this.#restoreOriginalContent()
    readingFeaturesDocHandler(this.#doc)
    applyTextFilters(this.#doc, style.customTextFilters ?? [])
  }

  getChapterContent = () => {
    return this.#doc.body.textContent
  }

  // Character offset of the live reading position inside the current chapter.
  //
  // Counted exactly the way getChapterContent builds its string — every Text
  // node under body, concatenated — so a plugin's mark ranges and the reader's
  // own position share one coordinate space. Returns null when there is no
  // measurable position (fixed layout, PDF, or a fetch still in flight).
  // The document that currently holds the reading position.
  //
  // Not necessarily #doc: with a preloaded two-page spread the activated
  // document can lag behind the one the location range belongs to, and using
  // the wrong body makes every offset lookup fail the containment check.
  activeDocument = () => {
    const range = this.view?.lastLocation?.range
    const owner = range?.startContainer?.ownerDocument
    if (owner?.body) return owner
    return this.#doc ?? null
  }

  getCharacterOffset = () => {
    const doc = this.activeDocument()
    const range = this.view?.lastLocation?.range
    if (!doc?.body || !range) return null
    return characterOffsetOf(doc.body, range.startContainer, range.startOffset)
  }


  // Chapter text plus the offset, fetched together so the position cannot move
  // between the two halves of the answer.
  getChapterSegments = async (options = {}) => {
    const target = options?.href
    // Same document the position is measured in, so the two halves of the
    // answer share one coordinate space.
    let doc = this.activeDocument()
    let href = null
    if (target) {
      const resolved = await this.view?.resolveNavigation?.(target)
      if (!resolved || resolved.index == null) return null
      const section = this.view.book?.sections?.[resolved.index]
      if (!section?.createDocument) return null
      doc = await section.createDocument()
      href = target
    } else {
      href = this.view?.lastLocation?.tocItem?.href ?? ''
    }
    if (!doc?.body) return null
    return {
      href,
      ...chapterTextWindow(doc.body.textContent ?? '', {
        from: options?.from,
        maxCharacters: options?.maxCharacters,
        offset: target ? null : this.getCharacterOffset(),
      }),
    }
  }

  // Flattened table of contents, so a plugin can plan a whole-book pass.
  getTocEntries = () => {
    const flat = []
    const walk = (items, depth) => {
      for (const item of items ?? []) {
        if (flat.length >= 2000) return
        if (item?.href) {
          flat.push({
            href: item.href,
            title: item.label ?? '',
            depth: Math.min(depth, 16),
          })
        }
        walk(item?.subitems, depth + 1)
      }
    }
    walk(this.view?.book?.toc, 1)
    return flat
  }

  getChapterContentByHref = async (target, options = {}) => {
    if (!target) return ''
    if (!this.view?.book?.sections) return ''

    const resolved = await this.view.resolveNavigation?.(target)
    if (!resolved || resolved.index == null) return ''

    const section = this.view.book.sections[resolved.index]
    if (!section?.createDocument) return ''

    const doc = await section.createDocument()
    let content = doc?.body?.textContent ?? ''

    if (!content) return ''

    const rawMax = options?.maxChars
    const numericMax = rawMax == null ? null : Number(rawMax)
    const maxChars = Number.isFinite(numericMax) && numericMax > 0
      ? Math.floor(numericMax)
      : null

    if (maxChars != null && content.length > maxChars) {
      content = content.slice(0, maxChars)
    }

    return content
  }

  getPreviousContent = (count = 2000) => {
    let currentContainer = this.view.lastLocation?.range?.endContainer?.parentElement;
    if (!currentContainer) return '';

    let text = '';
    while (text.length < count && currentContainer) {
      text = currentContainer.textContent + text;
      currentContainer = currentContainer.previousSibling;
    }

    return text;

  }

  getSelection = () => {
    const selection = this.#doc.getSelection();
    const range = getSelectionRange(selection);
    return range;
  }

  #ignoreTouch = () => {
    return this.view.renderer.scrollProp === 'scrollTop'
  }


  #onTouchStart = ({ detail: e }) => {
    if (this.#ignoreTouch()) return;

    this.#bookMarkExists = !!document.getElementById('bookmark-icon');
    this.#upTriggered = false;

    // Check if touch started from the top 10% of the screen
    // If so, disable bookmark gesture to avoid conflict with system control center
    const touch = e.touch;
    const screenHeight = window.innerHeight;
    const startY = touch?.screenY ?? touch?.clientY ?? 0;
    this.#ignoreBookmarkGesture = startY < screenHeight * 0.1;
  }

  #onTouchMove = ({ detail: e }) => {
    if (this.#ignoreTouch()) return;
    if (!e.touchState || e.touchState.pinched || e.touchState.cancelled) return;

    const mainView = this.view.shadowRoot.children[0]
    if (e.touchState.direction === 'vertical') {
      const deltaY = e.touchState.delta.y;

      if (deltaY > 0) {
        // Only show bookmark pull-down UI if touch did not start from top 10%
        if (!this.#ignoreBookmarkGesture) {
          // Mobile page mode must not drag the whole reading surface on a
          // small diagonal swipe. Keep deliberate bookmark gestures available.
          if (this.view.renderer.getAttribute('mobile-touch-paging') === 'true') {
            if (deltaY <= 60) return;
          } else mainView.style.transform = `translateY(${Math.sqrt(deltaY * 50)}px)`;
          this.#showBookmarkIcon(deltaY);
        }
      } else if (deltaY < -60) {
        if (!this.#upTriggered) {
          this.#upTriggered = true;
          window.pullUp()
        }
      }
    }
  }

  #onTouchEnd = ({ detail: e }) => {
    // Native continuous scrolling already crossed the boundary. Reusing the
    // old end-of-chapter swipe here would advance twice and skip text.
    if (this.view.renderer.continuous) return
    if (!e.touchState || e.touchState.pinched || e.touchState.cancelled) {
      const mainView = this.view.shadowRoot.children[0];
      mainView.style.transform = '';
      this.#hideBookmarkIcon();
      return;
    }
    if (this.#ignoreTouch()) {
      if (e.touchState.direction === 'vertical') {
        const renderer = this.view.renderer;
        const scrollTop = renderer.shadowRoot.querySelector('#container').scrollTop;
        const deltaY = e.touchState.delta.y;
        const swipeThreshold = 60;

        if (deltaY > swipeThreshold && scrollTop <= 1) {
          renderer.shadowRoot.querySelector('#container').scrollTop = 0;
          prevPage();
        } else if (deltaY < -swipeThreshold && renderer.viewSize - renderer.end <= 1) {
          nextPage();
        }
        return;
      }
    }

    const mainView = this.view.shadowRoot.children[0]
    if (e.touchState.direction === 'vertical') {
      const deltaY = e.touchState.delta.y;

      if (deltaY < -60) {
        // console.log('UP');
      } else if (deltaY > 60) {
        // Only handle bookmark if touch did not start from top 10% of screen
        if (!this.#ignoreBookmarkGesture) {
          if (this.#bookMarkExists) {
            this.#hideBookmarkIcon();
            this.handleBookmark(true);
          } else {
            this.#showBookmarkIcon(deltaY);
            this.handleBookmark(false);
          }
        }
      } else {
        this.#hideBookmarkIcon();
      }

      mainView.style.transition = 'transform 0.3s ease-out';
      mainView.style.transform = 'translateY(0px)';

      setTimeout(() => {
        mainView.style.transition = '';
      }, 300);
    }
  }

  #showBookmarkIcon = (deltaY) => {
    let bookmarkIcon = document.getElementById('bookmark-icon');

    const bookMarkSvg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 24"><g data-name="Layer 2"><g data-name="bookmark"><rect width="8" height="24" opacity="0"/><path d="M2 21a1 1 0 0 1-.49-.13A1 1 0 0 1 1 20V5.33A2.28 2.28 0 0 1 3.2 3h1.6A2.28 2.28 0 0 1 7 5.33V20a1 1 0 0 1-.5.86 1 1 0 0 1-1 0L4 19.07l-1.5 1.79A1 1 0 0 1 2 21z" fill="#215a8f"/></g></g></svg>`

    if (!bookmarkIcon) {
      bookmarkIcon = document.createElement('div');
      bookmarkIcon.id = 'bookmark-icon';
      bookmarkIcon.innerHTML = bookMarkSvg;
      bookmarkIcon.style.cssText = `
        height: 80px;
        width: 26px;
        position: fixed;
        top: -16px;
        right: 20px;
        font-size: 24px;
        opacity: 0;
        transition: opacity 0.2s ease;
        z-index: 1000;
        pointer-events: none;
      `;
      document.body.appendChild(bookmarkIcon);
    }

    const opacity = Math.min(deltaY / 60, 1);
    bookmarkIcon.style.opacity = opacity;
  }

  #hideBookmarkIcon = () => {
    const bookmarkIcon = document.getElementById('bookmark-icon');
    if (bookmarkIcon) {
      bookmarkIcon.style.transition = 'opacity 0.3s ease-out';
      bookmarkIcon.style.opacity = '0';

      setTimeout(() => {
        if (bookmarkIcon && bookmarkIcon.parentNode) {
          bookmarkIcon.parentNode.removeChild(bookmarkIcon);
        }
      }, 300);
    }
  }

  handleBookmark = (remove, edit = false) => {
    const location = this.view.lastLocation
    const cfi = remove || (edit && this.#bookmarkInfo.exists) ? this.#bookmarkInfo.cfi : location?.cfi
    if (!cfi) return
    const start = location?.range?.startContainer
    let content = (start?.data ?? start?.innerText ?? '').trim()
    if (content.length > 200) {
      content = content.slice(0, 200) + '...'
    }
    const percentage = location?.fraction ?? 0

    callFlutter('handleBookmark', {
      remove, edit,
      detail: {
        cfi,
        content,
        percentage,
        page: this.view.isFixedLayout ? location?.section?.current : null
      }
    })
  }

  get toc() {
    const sectionFractions = this.view.getSectionFractions()
    const currentHref = this.view.lastLocation?.tocItem?.href?.split('#')[0] ?? 'Not Found'
    let currentChapterIndex = sectionFractions.findIndex(s => s.href === currentHref)
    if (currentChapterIndex === -1) {
      currentChapterIndex = 0;
    }
    const currentSectionStart = sectionFractions[currentChapterIndex]?.fraction || 0
    const nextSectionStart = sectionFractions[currentChapterIndex + 1]?.fraction || 1
    const currentSectionPages = this.view.lastLocation?.chapterLocation.total || 1

    const totalPages = currentSectionPages / (nextSectionStart - currentSectionStart)

    const getFractionByHref = (href) => {
      if (!href) return 0;
      href = href.split('#')[0]
      const section = sectionFractions.find(s => s.href === href)
      return section ? section.fraction : 0
    }

    const buildItems = (item, level) => {
      return item?.map(item => ({
        label: item.label,
        href: item.href,
        id: item.id,
        level,
        startPercentage: item.startPercentage ?? getFractionByHref(item.href),
        startPage: item.startPage ?? Math.ceil(getFractionByHref(item.href) * totalPages),
        subitems: buildItems(item.subitems, level + 1)
      })) || [];
    }
    return buildItems(this.view.book.toc, 1)
  }
}


const open = async (file, cfi) => {
  // Metadata extraction must not wait for an offscreen reader to paginate.
  if (importing) {
    const started = Date.now()
    const book = await loadBook(file)
    await getMetadata(book, urlParams.get('inspectDocumentOnImport') === 'true', Date.now() - started)
    return
  }
  const reader = new Reader()
  globalThis.reader = reader
  await reader.open(file, cfi)
  
  // Initialize code highlighting if theme is set
  if (style.codeHighlightTheme && style.codeHighlightTheme !== 'off') {
    changeCodeHighlightTheme(style.codeHighlightTheme)
  }
  
  if (!importing) {
    callFlutter('onLoadEnd')
    onSetToc()
    callFlutter('renderAnnotations')
  }
}


const callFlutter = (name, data) => {
  // console.log('callFlutter', name, data)
  return window.flutter_inappwebview.callHandler(name, data)
}

const manga = mangaReader({
  contents: () => globalThis.reader?.view?.renderer?.getContents?.() ?? [],
  viewport: () => ({width: window.innerWidth, height: window.innerHeight}),
  request: (page, epoch) => callFlutter('onMangaPage', {page, epoch}),
  cancel: (page, epoch) => { void callFlutter('cancelMangaPage', {page, epoch}).catch(() => {}) },
})
window.setMangaReader = manga.configure
window.addEventListener('resize', manga.schedule)

const autoScroll = new ReaderAutoScroll({
  renderer: () => globalThis.reader?.view?.renderer,
  canRun: () => !isPdf && reader?.view?.isFixedLayout !== true && style?.pageTurnStyle === 'scroll' &&
    !window.readerApplyingSync && !window.isFootNoteOpen(),
  onStop: (reason, session) => { void callFlutter('onAutoScrollStopped', { reason, session }).catch(() => {}) },
})
window.setReaderAutoScroll = options => autoScroll.set({
  ...options, eInkMode: style?.eInkMode === true,
})
window.stopReaderAutoScroll = reason => {
  autoScroll.stop(reason)
  return onRelocated.pending ?? Promise.resolve()
}

const setStyle = (oldStyle) => {
  if (!oldStyle || JSON.stringify(style.customTextFilters ?? []) !== JSON.stringify(oldStyle.customTextFilters ?? [])) {
    for (const {doc} of reader.view.renderer?.getContents?.() ?? []) {
      applyTextFilters(doc, style.customTextFilters ?? []);
    }
  }
  const paintKeys = ['backgroundColor', 'fontColor', 'readingNightMode',
    'backgroundImage', 'bgimgBlur', 'bgimgOpacity', 'bgimgFit', 'verticalPageChrome',
    'pageCurl', 'selectionSafeInsets']
  // Flutter resends the full settings payload when Android hides its system bars.
  // A horizontal chapter does not use the vertical gutters for pagination.
  if (oldStyle?.verticalPageInsets && style.verticalPageInsets &&
      (style.writingMode === 'horizontal-tb' ||
       (style.writingMode === 'auto' && reader.view.renderer.writingMode === 'horizontal-tb')))
    paintKeys.push('verticalPageInsets')
  const paintOnly = !!oldStyle && Object.keys(style).every(key =>
    style[key] === oldStyle[key] || paintKeys.includes(key) ||
    (typeof style[key] === 'object' && JSON.stringify(style[key]) === JSON.stringify(oldStyle[key])))
  const previousCfi = reader.view.lastLocation?.cfi
  applyReaderMotion(document, style.eInkMode === true && style.eInkDisableAnimations !== false)
  document.documentElement.style.backgroundColor = style.backgroundColor
  const turn = {
    scroll: false,
    animated: true
  }

  switch (style.pageTurnStyle) {
    case 'slide':
      turn.scroll = false
      turn.animated = true
      break
    case 'scroll':
      turn.scroll = true
      turn.animated = true
      break
    case "noAnimation":
      turn.scroll = false
      turn.animated = false
      break
  }

  // E-ink keeps the chosen paginated/scrolled layout, but does not animate
  // intermediate frames. Do not overwrite the user's saved page-turn style.
  if (style.eInkMode === true && style.eInkDisableAnimations !== false) turn.animated = false

  const renderer = reader.view.renderer
  const pageCurl = style.pageCurl === true && style.pageTurnStyle === 'slide' && turn.animated &&
    !isPdf && !reader.view.isFixedLayout
  renderer.toggleAttribute?.('page-curl', pageCurl)
  renderer.capturePageCurl = pageCurl && !style.allowScript &&
      ['android', 'ios', 'macos', 'windows'].includes(style.readerPlatform)
    ? () => window.flutter_inappwebview.callHandler('capturePageCurl') : undefined

  if (!paintOnly) {
    const attributes = {
      'reader-platform': style.readerPlatform ?? '',
      'mobile-image-fit': String(style.mobileImageFit === true),
      'mobile-touch-paging': String(style.mobileTouchPaging === true),
      'desktop-page-input': String(style.desktopPageInput === true),
      'tap-only-page-turn': String(style.tapOnlyPageTurn === true),
      'scroll-page-percent': String(style.scrollPagePercent ?? 80),
      'scroll-auto-align': String(style.scrollAutoAlign !== false),
      'flow': turn.scroll ? 'scrolled' : 'paginated',
      // Speculative documents must never execute author scripts.
      'continuous-scroll': String(style.continuousScroll !== false && !style.allowScript &&
        !style.writingMode?.startsWith('vertical')),
      'top-margin': `${style.topMargin}px`,
      'bottom-margin': `${style.bottomMargin}px`,
      'gap': `${style.sideMargin}%`,
      'max-column-count': style.maxColumnCount,
      'column-threshold': `${style.columnThreshold}px`,
      'animated': turn.animated ? 'true' : null,
    }
    // Commit one coherent layout instead of paginating after every margin/flow change.
    if (renderer.setLayoutAttributes) renderer.setLayoutAttributes(attributes)
    else for (const [name, value] of Object.entries(attributes)) {
      if (value === null) renderer.removeAttribute(name)
      else renderer.setAttribute(name, value)
    }
  }
  applyVerticalPageChrome(reader.view.renderer, style)
  reader.view.renderer.setAttribute('background-color', style.backgroundColor)
  reader.view.renderer.setPdfNightMode?.(style.readingNightMode === true, style.backgroundColor, style.fontColor)
  reader.view.renderer.setAttribute('bgimg-url', style.backgroundImage)
  reader.view.renderer.setAttribute('bgimg-blur', style.bgimgBlur ?? 0)
  reader.view.renderer.setAttribute('bgimg-opacity', style.bgimgOpacity ?? 1)
  reader.view.renderer.setAttribute('bgimg-fit', style.bgimgFit ?? 'cover')

  const fontSize = Number(style.fontSize)
  const newStyle = {
    // Keep the default slider position at the publisher's original size.
    publisherFontScale: style.useBookStyles && !isPdf && !reader.view.isFixedLayout &&
      !reader.view.scannedImageDocument && Number.isFinite(fontSize)
      ? Math.min(3, Math.max(.5, fontSize)) / 1.4 : null,
    ignoreBlankParagraphs: style.ignoreBlankParagraphs === true && !isPdf && !reader.view.isFixedLayout,
    verticalRedFrame: style.verticalRedFrame === true && !!style.verticalPageInsets,
    eInkMode: style.eInkMode,
    eInkDisableAnimations: style.eInkDisableAnimations,
    fontSize: style.fontSize,
    fontName: style.fontName,
    fontPath: style.fontPath,
    englishFontName: style.englishFontName,
    englishFontPath: style.englishFontPath,
    fontWeight: style.fontWeight,
    simulateBold: style.simulateBold,
    letterSpacing: style.letterSpacing,
    spacing: style.spacing,
    paragraphSpacing: style.paragraphSpacing,
    textIndent: style.textIndent,
    fontColor: style.fontColor,
    backgroundColor: style.backgroundColor,
    justify: style.justify,
    textAlign: style.textAlign,
    hyphenate: style.hyphenate,
    writingMode: style.writingMode,
    backgroundImage: style.backgroundImage,
    flow: turn.scroll,
    customCSS: style.customCSS,
    customCSSEnabled: style.customCSSEnabled,
    useBookStyles: style.useBookStyles,
    headingFontSize: style.headingFontSize
  }
  reader.view.renderer.setStyles?.(getCSS(newStyle), { paintOnly, fontColor: style.fontColor })
  if (!paintOnly) {
    highlightWarnings.clear()
    for (const { doc } of reader.view.renderer.getContents?.() ?? []) updateCustomHighlights(doc, true)
  }

  if (!style.useBookStyles && style.fontColor) {
    fixHeadingColor(style.fontColor)
  }

  if (!oldStyle) {
    return
  }

  if (oldStyle?.writingMode !== style.writingMode ||
    (oldStyle?.continuousScroll !== style.continuousScroll && turn.scroll) ||
    oldStyle?.pageTurnStyle !== style.pageTurnStyle && [oldStyle?.pageTurnStyle, style.pageTurnStyle].includes('scroll')
  ) {
    refreshLayout(previousCfi)
  }
}

const refreshLayout = (cfi = reader.view.lastLocation?.cfi) => {
  // Refresh in place; visiting the next chapter here used to publish a false
  // reading position and could move an active speech cursor.
  if (cfi) return reader.view.goTo(cfi, { recordHistory: false })
  reader.view.renderer.render?.()
}


const onRelocated = (currentInfo) => {
  // Auto mode only knows the document's writing direction after loading it.
  applyVerticalPageChrome(reader.view.renderer, style)
  const chapterTitle = currentInfo.tocItem?.label
  const chapterHref = currentInfo.tocItem?.href
  const chapterTotalPages = currentInfo.chapterLocation.total
  const chapterCurrentPage = currentInfo.chapterLocation.current
  const bookTotalPages = currentInfo.location.total
  const bookCurrentPage = currentInfo.location.current
  const cfi = currentInfo.cfi
  const percentage = currentInfo.fraction

  onRelocated.pending = Promise.resolve(callFlutter('onRelocated', {
    pdfRegion: currentInfo.pdfRegion,
    readingAction: currentInfo.readingAction === true && !window.readerApplyingSync,
    chapterTitle,
    chapterHref,
    chapterTotalPages,
    chapterCurrentPage,
    currentChapter: (currentInfo.section?.current ?? 0) + 1,
    totalChapters: currentInfo.section?.total ?? reader.view.book.sections.length,
    bookTotalPages,
    bookCurrentPage,
    cfi,
    percentage,
    bookmark: currentInfo.bookmark,
    writingMode: reader.view.renderer.writingMode,
  }))
  // Synchronous event callers ignore the promise; explicit stop can await it.
  void onRelocated.pending.catch(() => {})
  return onRelocated.pending
}

const onAnnotationClick = (annotation) => callFlutter('onAnnotationClick', annotation)

const onClickView = async (x, y, renderer) => {
  try {
    if (await callFlutter('onReaderTap', { x, y }) === true) return
  } catch { /* Older hosts keep the existing tap action. */ }
  const reverse = renderer?.pdfReading === true && reverseSinglePage(renderer.pdfView)
  return callFlutter('onClick', { x, y, reverse })
}

const onExternalLink = (link) => callFlutter('onExternalLink', link)

const onSetToc = () => {
  callFlutter('onSetToc', reader.toc)
  callFlutter('onSetProgressChapters', reader.view.getProgressChapters())
}

const getMetadata = async (book, inspectDocument = false, parseMs = 0) => {
  const started = Date.now()
  // Run bounded local classification during import, alongside cover decoding.
  // Normal reading and cover-only restoration never initiate this work.
  const documentMode = inspectDocument ? detectDocumentReadingMode(book) : Promise.resolve(null)
  let cover = null
  let timer
  try {
    cover = await Promise.race([
      (async () => {
        const blob = await book.getCover?.()
        if (!blob) return null
        return new Promise((resolve, reject) => {
          const fileReader = new FileReader()
          fileReader.onload = () => resolve(fileReader.result)
          fileReader.onerror = () => reject(fileReader.error)
          fileReader.readAsDataURL(blob)
        })
      })(),
      new Promise(resolve => { timer = setTimeout(() => resolve(null), 8000) }),
    ])
  } catch (error) {
    // Missing/broken cover does not make a readable book invalid.
    console.warn('Cover unavailable', error)
  } finally { clearTimeout(timer) }
  await callFlutter('onMetadata', { ...book.metadata, cover, parseMs, coverMs: Date.now() - started,
    documentReadingMode: await documentMode })
}

window.refreshToc = () => onSetToc()
window.setDocumentReaderActive = (active, keyboardActive = active, verticalShortcuts) => {
  if (reader && verticalShortcuts) reader.verticalShortcuts = verticalShortcuts
  if (active !== true) autoScroll.stop('inactive')
  if (reader) reader.keyboardActive = active === true && keyboardActive === true;
  if (reader?.view?.renderer) reader.view.renderer.readerActive = active === true;
}
window.setPdfReadingView = value => reader?.view?.renderer?.setPdfView?.(value) ?? false
window.panPdfReadingView = (dx, dy) => reader?.view?.renderer?.panPdfView?.(dx, dy) ?? false
window.zoomPdfReadingView = (zoom, reset) => reader?.view?.renderer?.zoomPdfView?.(zoom, reset) ?? false
window.setPdfBoxZoom = enabled => reader?.view?.renderer?.setPdfBoxZoom?.(enabled) ?? false
window.turnPdfPageFromWheel = direction => {
  const view = reader?.view, renderer = view?.renderer
  if (!isPdf || !renderer?.readerActive || renderer.isNavigating ||
      renderer.pdfWheelPans || window.isFootNoteOpen()) return
  if (direction === 1) return view.next()
  if (direction === -1) return view.prev()
}
window.setPdfReadingLayout = async (config, enabled, view) => {
  // Disabling crop keeps zoom available without silently re-enabling saved crops.
  const layout = enabled ? config : {version:1,pages:{}}
  if (reader?.view?.book?.resources || reader?.view?.book?.imageDocumentSource) return reader.view.setImageReading(true,
    {layout,view}, () => setStyle())
  const renderer = reader?.view?.renderer
  if (!renderer?.setPdfLayout) return false
  return renderer.setPdfLayout(layout, true)
}
// Explicit preview session: no edits to sections, source files, CFIs or the
// main reader's position. Closing invalidates pending bridge encodings too.
let pdfRegionSession = 0
let epubImageSource, epubImageBook, epubReflowCropBook
const getEpubImageSource = async () => {
  const book = reader?.view?.book
  if (!book?.sections || book.documentAnalysis || !(book.resources || book.imageDocumentSource)) throw new Error('An image-book document is required')
  if (epubImageBook !== book || !epubImageSource) {
    epubImageSource?.clear()
    const { createEpubImageSource } = await import('./epub-image-source.js')
    if (book !== reader?.view?.book) throw new DOMException('Book changed', 'AbortError')
    epubImageBook = book
    epubImageSource = createEpubImageSource(book)
    epubReflowCropBook = {cropRegionRenderer: epubImageSource}
  }
  return epubImageSource
}
window.getEpubImageInfo = async page => {
  const source = await getEpubImageSource()
  const index = reader.view.lastLocation?.section?.current ?? reader.view.renderer?.index ?? 0
  return source.info(page ?? index)
}
window.cancelEpubImageRender = () => epubImageSource?.cancel()
window.closeEpubImagePreview = () => { pdfRegionSession++; epubImageSource?.clear() }
window.addEventListener('pagehide', () => epubImageSource?.clear())
window.closePdfRegionPreview = () => {
  pdfRegionSession++
  reader?.view?.book?.regionRenderer?.clear()
}
window.getPdfRegionInfo = async page => {
  const source = reader?.view?.book?.regionRenderer
  if (!source) throw new Error('PDF region preview is only available for PDF')
  const current = reader.view.renderer?.index
  return source.info(page ?? (Number.isInteger(current) && current >= 0 ? current : 0))
}
window.cancelPdfRegionRender = () => reader?.view?.book?.regionRenderer?.cancel()
window.getDocumentReflowInfo = async (page, config, enabled, imageEpub, hideWatermarks) => {
  const book = reader?.view?.book, session = pdfRegionSession
  const info = await (imageEpub ? window.getEpubImageInfo(page) : window.getPdfRegionInfo(page))
  if (info.imageOnly === false) return info
  const active = () => book === reader?.view?.book && session === pdfRegionSession
  if (!active()) throw new DOMException('Document changed', 'AbortError')
  const region = await resolveReflowRegion(config, info.page,
    imageEpub ? epubReflowCropBook : book, {enabled, hideWatermarks, active})
  if (!active()) throw new DOMException('Document changed', 'AbortError')
  return {...info, region, hideWatermarks}
}
window.getPdfPageNumbering = async () => {
  const book = reader?.view?.book
  return await book?.detectPageNumbering?.() ?? {}
}
window.renderPdfRegion = async request => {
  const book = reader?.view?.book, session = pdfRegionSession
  const thumbnail = request.source === 'pdf-thumbnail'
  const source = thumbnail ? book?.thumbnailRenderer
    : request.source === 'epub' ? await getEpubImageSource() : book?.regionRenderer
  if (!source) throw new Error('PDF region preview unavailable')
  const result = await source.render(thumbnail ? { page: request.page, width: 160, height: 220 } : request)
  const dataUrl = await new Promise((resolve, reject) => {
    const fileReader = new FileReader()
    fileReader.onload = () => resolve(fileReader.result)
    fileReader.onerror = () => reject(fileReader.error)
    fileReader.readAsDataURL(result.blob)
  })
  if ((!thumbnail && session !== pdfRegionSession) || book !== reader?.view?.book)
    throw new DOMException('PDF preview closed', 'AbortError')
  return { dataUrl, page: result.page, width: result.width, height: result.height,
    ...(result.cropDetection ? {cropDetection:result.cropDetection} : {}) }
}
window.extractDocumentText = async request => {
  const book = reader?.view?.book
  if (!book) throw new Error('No document')
  const result = book.extractPageText
    ? await book.extractPageText(request) : {text:'',page:request.page,source:'image'}
  if (book !== reader?.view?.book) throw new DOMException('Document changed','AbortError')
  return result
}
// Detailed inspection is user-requested. Automatic menu classification happens
// during import only; opening an existing book never samples its body.
let documentAnalysisController
window.cancelDocumentAnalysis = () => { documentAnalysisController?.abort(); epubImageSource?.cancel() }
window.analyzeReaderDocument = async () => {
  documentAnalysisController?.abort()
  const controller = new AbortController()
  documentAnalysisController = controller
  const { signal } = controller
  const book = reader.view.book
  try {
    if (book.documentAnalysis) return await book.documentAnalysis.sample({ signal })
    const sections = book.sections ?? [], pages = []
    for (const index of samplePageIndices(sections.length)) {
      checkCancelled(signal)
      const section = sections[index]
      const doc = await section.createDocument?.()
      checkCancelled(signal)
      if (!doc) continue
      const excluded = section.linear === 'no' || book.landmarks?.some(item =>
        item.type?.some(type => ['cover', 'toc'].includes(type)) &&
        item.href?.split('#')[0] === section.id)
      let evidence = analyzeEpubSection(doc, {index,href:section.id,excluded})
      if (!excluded && evidence.images.length && evidence.characters < 80 && (book.resources || book.imageDocumentSource)) {
        try { evidence = await (await getEpubImageSource()).inspect(index, {signal}) }
        catch (error) { checkCancelled(signal); /* keep uncertain evidence for unsupported layouts */ }
      }
      pages.push(evidence)
      await new Promise(resolve => setTimeout(resolve,0))
    }
    return {format:'epub', ...summarizePages(pages,sections.length)}
  } finally {
    if (documentAnalysisController === controller) documentAnalysisController = null
  }
}
window.getIndexToc = () => reader.view.book.indexToc ?? reader.toc

window.updateVerticalPageChrome = chrome => {
  style.verticalPageChrome = chrome
  applyVerticalPageChrome(reader?.view?.renderer, style)
}

window.changeStyle = (newStyle) => {
  const oldStyle = style
  style = { ...style, ...newStyle }
  console.log('changeStyle', JSON.stringify(style))
  if ((oldStyle?.eInkMode === true) !== (style.eInkMode === true)) autoScroll.stop('mode')
  if (oldStyle.eInkMode !== style.eInkMode && !footnoteBackdrop.hidden) closeFootnote()
  setStyle(oldStyle)
  autoScroll.refresh()
  
  // Update code highlighting theme if changed
  if (newStyle.codeHighlightTheme !== undefined) {
    changeCodeHighlightTheme(newStyle.codeHighlightTheme)
  }
}

window.goToHref = href => reader.view.goTo(href)

window.retryReaderChapter = () => reader.view.renderer.retryNavigation?.()
  .catch(error => console.error(error))

window.goToCfi = cfi => reader.view.goTo(cfi)
window.goToDocumentOriginalPage = async page => {
  if (!Number.isInteger(page) || page < 0 || page >= reader.view.book.sections.length) return false
  const result = await reader.view.goTo(page, {recordHistory:false})
  return result !== false && result != null
}
// Search has its own origin/previous/next controls, not a history entry per hit.
window.goToSearchResult = async cfi => !!(await reader.view.goTo(cfi, { recordHistory: false }))

window.restoreSyncedReadingPosition = async (cfi, initial = false) => {
  // Flutter confirms the opening cursor after the reader is already interactive.
  // Never replay that jump over the first user turn, even if it is in flight.
  const view = reader.view
  if (initial && cfi && (view.initialCfi === cfi ||
      (view.renderer.pdfReading && view.lastLocation?.cfi === cfi))) return true
  if (view.renderer.isNavigating) return false
  window.readerApplyingSync = true
  try {
    const resolved = await reader.view.goTo(cfi, { recordHistory: false })
    return resolved !== false && resolved != null
  } finally {
    window.readerApplyingSync = false
  }
}

window.goToPercent = percent => reader.view.goToFraction(percent)

window.nextPage = () => reader.view.next()

window.turnPageFromKeyboard = direction => reader.turnFromKeyboard(direction)
window.panDocumentFromKeyboard = key => reader.panFromKeyboard(key)
window.readerActionFromKeyboard = action => reader.actionFromKeyboard(action)

window.prevPage = () => reader.view.prev()

window.setScroll = () => {
  style.scroll = true
  style.animated = true
  setStyle()
}

window.setPaginated = () => {
  style.scroll = false
  style.animated = true
  setStyle()
}

window.setNoAnimation = () => {
  style.scroll = false
  style.animated = false
  setStyle()
}

const onSelectionEnd = (selection) => {
  if (window.isFootNoteOpen()) {
    callFlutter('onSelectionEnd', { ...selection, footnote: true })
  } else {
    callFlutter('onSelectionEnd', { ...selection, footnote: false })
  }
}

window.showContextMenu = () => {
  if (window.isFootNoteOpen()) {
    footnoteSelection()
  } else {
    reader.showContextMenu()
  }
}

// Native Android action mode is authoritative when DOM touch/caret events are
// missing or when it restores its original one-character range late.
window.onNativeReaderLongPress = () => {
  if (!reader.view?.renderer || reader.view.isFixedLayout || isPdf || window.isFootNoteOpen()) return;
  for (const { doc } of reader.view.renderer.getContents())
    smartSelectionDocuments.get(doc)?.nativeLongPress?.();
}

window.openBookImageGallery = () => reader.openImageGallery(reader.view)
window.bookImageGalleryIndex = token => token === reader.imageGalleryToken
  ? reader.imageGallery?.index() : null
window.bookImageGalleryImage = (token, index) => token === reader.imageGalleryToken
  ? reader.imageGallery?.image(index) : null
window.goToBookImage = (token, index) => token === reader.imageGalleryToken
  ? reader.imageGallery?.locate(reader.view, index) ?? false : false
window.closeBookImageGallery = token => {
  if (token === reader.imageGalleryToken) {
    reader.imageGallery?.close()
    reader.imageGallery = null
  }
}

window.getSelection = () => reader.getSelection()

window.clearSelection = () => reader.view.deselect()

window.setQuickMarkEnabled = (enabled, color, showMenu = false) => {
  if (!reader.view?.renderer) return false;
  quickMarkEnabled = enabled === true && !isPdf && !reader.view.isFixedLayout;
  quickMarkColor = color ?? quickMarkColor;
  quickMarkShowMenu = showMenu === true;
  for (const { doc } of reader.view.renderer.getContents()) {
    selectionNavigationDocuments.get(doc)?.reset();
    quickMarkDocuments.get(doc)?.setEnabled(quickMarkEnabled, quickMarkColor);
  }
  return quickMarkEnabled;
}

window.addAnnotation = (annotation) => reader.addAnnotation(annotation)

window.addBookmarkHere = edit => reader.handleBookmark(false, edit)

window.removeAnnotation = (cfi, bookmark) => reader.removeAnnotation(cfi, bookmark)

window.prevSection = () => reader.view.renderer.prevSection()

window.setScrollPagePercent = percent => {
  style.scrollPagePercent = Number.isFinite(percent) ? Math.max(80, Math.min(100, percent)) : 80
  reader.view.renderer.setAttribute('scroll-page-percent', String(style.scrollPagePercent))
}

window.setScrollAutoAlign = enabled => {
  style.scrollAutoAlign = enabled !== false
  reader.view.renderer.setAttribute('scroll-auto-align', String(style.scrollAutoAlign))
}

window.nextSection = () => reader.view.renderer.nextSection()

window.initTts = () => reader.view.initTTS()

const ttsNavigator = new TtsNavigator(() => reader.view)
window.ttsSetParagraphMode = (enabled, maxCharacters = 240, sentenceMode = false) => {
  const paragraphMode = enabled === true
  const limit = Number.isInteger(maxCharacters) && maxCharacters >= 100 && maxCharacters <= 2000
    ? maxCharacters : 240
  if ((reader.view.ttsParagraphMode === true) === paragraphMode
    && (!paragraphMode || (reader.view.ttsMaxCharacters === limit
      && reader.view.ttsSentenceMode === sentenceMode))) return
  // Switching service must not reuse a cursor with the old unit boundaries.
  ttsNavigator.stop()
  reader.view.initTTS(true)
  reader.view.ttsParagraphMode = paragraphMode
  reader.view.ttsMaxCharacters = limit
  reader.view.ttsSentenceMode = sentenceMode
}
window.ttsSetBackground = background => {
  const reader = globalThis.reader
  if (!reader) return
  reader.ttsBackground = background === true
  const view = reader.view
  if (!view) return
  view.ttsBackground = reader.ttsBackground
  if (!background) void view.syncTTSHighlight()
}
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) void globalThis.reader?.view?.syncTTSHighlight()
})
window.ttsStop = () => {
  ttsNavigator.stop()
  return reader.view.initTTS(true)
}

window.ttsHere = () => {
  return ttsNavigator.start(reader.view.lastLocation?.range)
}

window.ttsFromCfi = (cfi, preserveReadingPosition = false) =>
  ttsNavigator.startFromCfi(cfi, { preserveReadingPosition })

// Restore the audible passage's presentation without seeking or restarting
// the speech iterator, including while playback is paused.
window.ttsReturnToPosition = () => reader.view.syncTTSHighlight({ forceFollow: true })

window.ttsCurrentDetail = () => {
  initTts()
  return reader.view.tts.currentDetail()
}

window.ttsFollowProgress = progress => reader.view.followTTSProgress(progress)

window.ttsCollectDetails = (count = 1, includeCurrent = false, offset = 1) => {
  initTts()
  return reader.view.collectTTSDetails(count, { includeCurrent, offset })
}

window.ttsHighlightByCfi = cfi => {
  initTts()
  return reader.view.tts.highlightCfi(cfi)
}

window.ttsNextSection = () => ttsNavigator.move(1, { section: true, last: false })

window.ttsPrevSection = (last = false) => ttsNavigator.move(-1, { section: true, last })

window.ttsNext = () => ttsNavigator.move(1)

window.ttsPrev = () => ttsNavigator.move(-1)

window.ttsNextParagraph = () => ttsNavigator.move(1, { paragraph: true })

window.ttsPrevParagraph = () => ttsNavigator.move(-1, { paragraph: true })

window.ttsPrepare = () => reader.view.tts.prepare()

let searchGeneration = 0
window.clearSearch = () => {
  searchGeneration++
  reader.view.clearSearch()
}

window.search = async (text, opts) => {
  const generation = ++searchGeneration
  opts == null && (opts = {
    'scope': 'book',
    'matchCase': false,
    'matchDiacritics': false,
    'matchWholeWords': false,
  })
  const query = text.trim()
  if (!query) return

  const index = opts.scope === 'section' ? reader.index : null

  try {
  for await (const result of reader.view.search({ ...opts, query, index })) {
    if (generation !== searchGeneration) return
    if (result === 'done') {
      callFlutter('onSearch', { process: 1.0, requestId: opts.requestId })
    }
    else if ('progress' in result)
      callFlutter('onSearch', { process: result.progress, requestId: opts.requestId })
    else {
      callFlutter('onSearch', { ...result, requestId: opts.requestId })
    }
  }
  } catch (_) {
    if (generation === searchGeneration)
      callFlutter('onSearch', { error: true, requestId: opts.requestId })
  }
}

window.back = () => reader.view.history.back()

window.clearNavigationHistory = () => reader.view.clearNavigationHistory()

window.forward = () => reader.view.history.forward()

window.renderAnnotations = (annotations) => reader.renderAnnotation(annotations)
window.replaceReadingAnnotations = annotations => reader.replaceReadingAnnotations(annotations)

window.theChapterContent = () => reader.getChapterContent()

window.previousContent = (count = 2000) => reader.getPreviousContent(count)

window.getChapterContentByHref = async (href, opts) =>
  reader.getChapterContentByHref(href, opts)

window.getChapterSegments = (opts) => reader.getChapterSegments(opts)

window.getCharacterOffset = () => reader.getCharacterOffset()
// Called only for an explicitly enabled reading reminder. Keep the excerpt
// inside the host until the reader chooses to launch a plugin action.
window.getReadingExcerpt = () => {
  const location = reader.view.lastLocation
  const text = location?.range?.toString() ?? ''
  return { cfi: location?.cfi, text: text.slice(-8000),
    offset: (reader.getCharacterOffset() ?? 0) + Math.max(0, text.length - 8000) }
}

const chapterCounters = new WeakMap()
window.getChapterWordCount = href => {
  const view = reader.view
  if (isPdf || !view?.book?.toc || !href) return null
  if (!chapterCounters.has(view.book)) chapterCounters.set(view.book, chapterCounter(view))
  return chapterCounters.get(view.book)(href)
}
window.getTocEntries = () => reader.getTocEntries()

// window.convertChinese = (mode) => reader.convertChinese(mode)

// window.bionicReading = (enable) => reader.bionicReading(enable)

window.isFootNoteOpen = () => footnoteDialog.style.display === 'block'

window.closeFootNote = closeFootnote

window.readingFeatures = (rules) => {
  readingRules = { ...readingRules, ...rules }
  reader.readingFeatures()
}

window.pullUp = () => {
  callFlutter('onPullUp')
}

// Code highlighting management
const CodeHighlighter = (() => {
  // Private state
  let currentTheme = null
  let prismLoaded = false
  let prismLoading = null // Promise for loading, to avoid duplicate loads
  const LOAD_TIMEOUT = 10000 // 10 seconds timeout
  const MAX_RETRIES = 2
  const PRISM_BASE_PATH = '/foliate-js/src/vendor/prism'
  
  // Track which documents have been processed to avoid duplicate work
  const processedDocs = new WeakSet()
  
  /**
   * Load a script with timeout and retry support
   */
  const loadScript = (src, timeout = LOAD_TIMEOUT) => {
    return new Promise((resolve, reject) => {
      const script = document.createElement('script')
      script.src = src
      
      const timeoutId = setTimeout(() => {
        reject(new Error(`Script load timeout: ${src}`))
      }, timeout)
      
      script.onload = () => {
        clearTimeout(timeoutId)
        resolve()
      }
      
      script.onerror = (error) => {
        clearTimeout(timeoutId)
        reject(new Error(`Failed to load script: ${src}`))
      }
      
      document.head.appendChild(script)
    })
  }
  
  /**
   * Load Prism.js library with retry support
   */
  const loadPrismLibrary = async (retryCount = 0) => {
    if (prismLoaded) return true
    
    // If already loading, wait for that promise
    if (prismLoading) {
      return prismLoading
    }
    
    prismLoading = (async () => {
      try {
        // Load Prism core
        await loadScript(`${PRISM_BASE_PATH}/prism-core.min.js`)
        // Load autoloader plugin
        await loadScript(`${PRISM_BASE_PATH}/prism-autoloader.min.js`)
        // Configure autoloader
        if (window.Prism?.plugins?.autoloader) {
          window.Prism.plugins.autoloader.languages_path = `${PRISM_BASE_PATH}/components/`
        } else {
          throw new Error('Prism autoloader not available after loading')
        }
        prismLoaded = true
        return true
      } catch (error) {
        console.error('[CodeHighlighter] Load error:', error.message)
        
        if (retryCount < MAX_RETRIES) {
          prismLoading = null
          return loadPrismLibrary(retryCount + 1)
        }
        
        console.error('[CodeHighlighter] Max retries reached, giving up')
        prismLoading = null
        return false
      }
    })()
    
    return prismLoading
  }

  /**
   * Get theme CSS URL
   */
  const getThemeCssUrl = (theme) => {
    if (!theme || theme === 'off') return null
    const cssFile = theme === 'default' 
      ? 'prism-default.min.css' 
      : `prism-${theme}.min.css`
    return new URL(`${PRISM_BASE_PATH}/themes/${cssFile}`, window.location.origin).href
  }
  
  /**
   * Inject or update theme CSS in a document
   */
  const injectThemeCss = (doc, theme) => {
    if (!doc?.head) return false
    
    // Remove existing theme
    const existingLink = doc.getElementById('prism-theme')
    if (existingLink) {
      existingLink.remove()
    }
    
    if (!theme || theme === 'off') return true
    
    const cssUrl = getThemeCssUrl(theme)
    if (!cssUrl) return false
    
    const link = doc.createElement('link')
    link.id = 'prism-theme'
    link.rel = 'stylesheet'
    link.href = cssUrl
    doc.head.appendChild(link)
    
    return true
  }
  
  /**
   * Detect programming language from element attributes and class names
   */
  const detectLanguage = (element) => {
    // Check data-language attribute
    const dataLang = element.getAttribute('data-language')
    if (dataLang) return dataLang.toLowerCase()
    
    // Check class names for language-xxx pattern
    const classMatch = element.className.match(/(?:^|\s)(?:language|lang)-(\w+)/)
    if (classMatch) return classMatch[1].toLowerCase()
    
    // Check type attribute (some epub use this)
    const typeAttr = element.getAttribute('type')
    if (typeAttr) {
      const typeMatch = typeAttr.match(/(?:text|application)\/(\w+)/)
      if (typeMatch) return typeMatch[1].toLowerCase()
    }
    
    // Check parent element for language hints
    const parent = element.parentElement
    if (parent) {
      const parentLang = parent.getAttribute('data-language') || 
                         parent.className.match(/(?:^|\s)(?:language|lang)-(\w+)/)?.[1]
      if (parentLang) return parentLang.toLowerCase()
    }
    
    // Default fallback - let Prism auto-detect or use plaintext
    return null
  }
  
  /**
   * Highlight a single code block
   */
  const highlightBlock = (block, doc) => {
    if (block.classList.contains('prism-highlighted')) return false
    
    try {
      // Detect language
      const lang = detectLanguage(block)
      if (lang && !block.classList.contains(`language-${lang}`)) {
        block.classList.add(`language-${lang}`)
      }
      
      window.Prism.highlightElement(block)
      block.classList.add('prism-highlighted')
      return true
    } catch (error) {
      console.warn('[CodeHighlighter] Failed to highlight block:', error.message)
      return false
    }
  }
  
  /**
   * Convert <pre> blocks without <code> children to proper structure
   */
  const normalizePreBlock = (preBlock, doc) => {
    if (preBlock.querySelector('code')) return null // Already has code child
    if (preBlock.classList.contains('prism-highlighted')) return null
    
    const lang = detectLanguage(preBlock) || 'plaintext'
    
    // Create a code element and move content into it
    const codeElement = doc.createElement('code')
    codeElement.className = `language-${lang}`
    codeElement.innerHTML = preBlock.innerHTML
    preBlock.innerHTML = ''
    preBlock.appendChild(codeElement)
    preBlock.classList.add(`language-${lang}`)
    
    return codeElement
  }
  
  /**
   * Apply code highlighting to a document
   * Uses requestIdleCallback for non-blocking processing of large code blocks
   */
  const applyHighlighting = async (theme, doc = document) => {
    if (!theme || theme === 'off' || !doc) return
    
    // Skip if already processed and theme hasn't changed
    if (processedDocs.has(doc) && theme === currentTheme) {
      return
    }
    
    // Find all code blocks
    const preCodeBlocks = Array.from(doc.querySelectorAll('pre code'))
    const preOnlyBlocks = Array.from(
      doc.querySelectorAll('pre.snippet, pre.code, pre[class*="language-"], pre[data-language]')
    )
    
    const totalBlocks = preCodeBlocks.length + preOnlyBlocks.length
    if (totalBlocks === 0) {
      processedDocs.add(doc)
      return
    }
    
    // Inject theme CSS for iframe documents
    if (doc !== document) {
      injectThemeCss(doc, theme)
    }
    
    // Ensure Prism is loaded
    const loaded = await loadPrismLibrary()
    if (!loaded || !window.Prism) {
      console.error('[CodeHighlighter] Prism not available, skipping highlighting')
      return
    }
    
    let highlightedCount = 0
    
    // Process pre-only blocks first (normalize to pre>code structure)
    for (const preBlock of preOnlyBlocks) {
      const codeElement = normalizePreBlock(preBlock, doc)
      if (codeElement) {
        preCodeBlocks.push(codeElement)
      }
    }
    
    // Highlight all code blocks
    // For large numbers of blocks, use chunked processing to avoid blocking
    const CHUNK_SIZE = 10
    
    for (let i = 0; i < preCodeBlocks.length; i += CHUNK_SIZE) {
      const chunk = preCodeBlocks.slice(i, i + CHUNK_SIZE)
      
      for (const block of chunk) {
        if (highlightBlock(block, doc)) {
          highlightedCount++
        }
      }
      
      // Yield to the browser between chunks for large files
      if (preCodeBlocks.length > CHUNK_SIZE && i + CHUNK_SIZE < preCodeBlocks.length) {
        await new Promise(resolve => setTimeout(resolve, 0))
      }
    }
    
    processedDocs.add(doc)
  }

  /**
   * Get all iframe documents from the reader view
   */
  const getAllIframeDocs = () => {
    const iframeDocs = []
    
    // Get documents from the reader's view renderer
    if (globalThis.reader?.view?.renderer?.getContents) {
      const contents = globalThis.reader.view.renderer.getContents() || []
      contents.forEach((content, index) => {
        if (content?.doc) {
          iframeDocs.push({ doc: content.doc, name: `view-content-${index}` })
        }
      })
    }
    
    // Fallback: query iframes directly
    document.querySelectorAll('iframe').forEach((iframe, index) => {
      try {
        const doc = iframe.contentDocument || iframe.contentWindow?.document
        if (doc && !iframeDocs.find(d => d.doc === doc)) {
          iframeDocs.push({ doc, name: `iframe-${index}` })
        }
      } catch (e) {
        // Cross-origin iframe, ignore
      }
    })
    
    return iframeDocs
  }
  
  /**
   * Change the code highlighting theme
   */
  const changeTheme = async (theme) => {
    if (theme === currentTheme) return

    const oldTheme = currentTheme
    currentTheme = theme
    
    // Update main document
    injectThemeCss(document, theme)
    
    if (theme === 'off') return
    
    // Update all iframe documents
    const iframeDocs = getAllIframeDocs()
    
    for (const { doc, name } of iframeDocs) {
      // Update theme CSS
      injectThemeCss(doc, theme)
      
      // Clear processed flag to allow re-highlighting
      processedDocs.delete(doc)
      
      // Clear prism-highlighted flags so blocks can be re-highlighted with new theme
      doc.querySelectorAll('.prism-highlighted').forEach(el => {
        el.classList.remove('prism-highlighted')
      })
      
      // Re-apply highlighting
      await applyHighlighting(theme, doc)
    }
  }
  
  /**
   * Get current theme
   */
  const getTheme = () => currentTheme
  
  /**
   * Check if Prism is loaded
   */
  const isLoaded = () => prismLoaded
  
  /**
   * Reset processed state for a document (useful when content changes)
   */
  const resetDocument = (doc) => {
    processedDocs.delete(doc)
  }
  
  // Public API
  return {
    loadPrismLibrary,
    applyHighlighting,
    changeTheme,
    getTheme,
    isLoaded,
    resetDocument,
    injectThemeCss
  }
})()

// Backward-compatible function aliases
const applyCodeHighlighting = (theme, doc) => CodeHighlighter.applyHighlighting(theme, doc)
const changeCodeHighlightTheme = (theme) => CodeHighlighter.changeTheme(theme)

window.initCodeHighlighting = (theme) => {
  changeCodeHighlightTheme(theme)
}

// get varible from url
var urlParams = new URLSearchParams(window.location.search)
var importing = JSON.parse(urlParams.get('importing'))
var url = JSON.parse(urlParams.get('url'))
var initialCfi = JSON.parse(urlParams.get('initialCfi'))
var style = JSON.parse(urlParams.get('style'))
var readingRules = JSON.parse(urlParams.get('readingRules'))

const openSource = async () => {
  const source = new URL(url, window.location.origin)
  // Only local, capability-backed PDFs are eligible for HTTP range reads.
  if (source.origin === window.location.origin && /^\/book\/[0-9a-f]{64}\.pdf$/.test(source.pathname)) {
    return open(source.href, initialCfi)
  }
  const res = await fetch(url)
  if (!res.ok) throw new Error(`Book request failed: HTTP ${res.status}`)
  return open(new File([await res.blob()], source.pathname), initialCfi)
}
openSource()
  .catch(async e => {
    if (importing) await callFlutter('onImportError', { name: e.name, message: e.message })
    else await callFlutter('onReaderLoadError', { name: e.name })
    console.error(e)
  })
