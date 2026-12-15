// Keep the final line (including custom-font descenders) inside the iframe's
// measured flow, with scrollable end space rather than clipped overflow.
// Reader font sizes are em multipliers, not CSS pixels. Keep the annotation
// at 80% of the reader instead of imposing a fixed device size.
export function footnoteFontSize(readerFontSize) {
  const size = Number(readerFontSize);
  return (Number.isFinite(size) && size > 0 ? size : 1.4) * 0.8;
}

export const footnoteLayoutCSS = `
html { --modu-align-pages: 0 !important; }
html, body { min-block-size: 0 !important; block-size: auto !important; }
body { display: flow-root !important; padding-block-end: 1em !important; }
.duokan-footnote-content { margin-inline: 0 !important; padding-inline: 0 !important; }
`;

// All sizes are outer border-box CSS pixels. The cap is AREA, not 25% of
// both dimensions (which would leave only 6.25% of the screen).
export function footnoteBoxSize({ width, height, textLength = 0, fontSize = 16,
  contentHeight = Infinity, chromeHeight = 18, desktop = false, measureHeight,
  vertical = false, contentWidth = Infinity, chromeWidth = 18, measureWidth }) {
  // Run the same fitting policy along the text's inline/block axes. A vertical
  // line's length is height; additional columns consume width, not height.
  // Transpose the viewport too, so the inverted shape still fits narrow phones.
  if (vertical) {
    const size = footnoteBoxSize({width: height, height: width, textLength,
      fontSize, desktop, contentHeight: contentWidth, chromeHeight: chromeWidth,
      measureHeight: measureWidth});
    return {width: size.height, height: size.width,
      maxWidth: size.maxHeight, maxHeight: size.width};
  }
  const w = Math.max(1, Number(width) || 1), h = Math.max(1, Number(height) || 1);
  const inset = Math.min(12, w / 10, h / 10);
  const area = w * h * 0.25;
  // Desktop notes need more visible lines, not an increasingly wide strip.
  // Keep mobile geometry unchanged and fit small desktop windows as well.
  const maxWidth = Math.min(w - inset * 2, Math.sqrt(area * (desktop ? 1.15 : 2)));
  const preferred = Math.sqrt(Math.max(1, textLength) * fontSize ** 2 * 2.1) + 24;
  const minWidth = desktop && textLength >= 80 ? 360 : 200;
  const boxWidth = Math.max(1, Math.floor(Math.min(maxWidth, Math.max(Math.min(minWidth, maxWidth), preferred))));
  const maxHeight = Math.max(1, Math.floor(Math.min(h - inset * 2,
    desktop ? h * 0.6 : Infinity, area / boxWidth)));
  // Medium/long desktop notes get comfortable reading space; one-line notes
  // still shrink to their contents. The area cap always takes precedence.
  const minHeight = desktop && textLength >= 80
    ? Math.max(240, fontSize * 1.5 * 6 + chromeHeight) : 0;
  const boxHeight = Math.max(1, Math.floor(Math.min(maxHeight,
    Math.max(minHeight, fontSize * 1.4 + chromeHeight, contentHeight + chromeHeight))));
  if (desktop && measureHeight) {
    // Try actual wrapped text at several widths. Prefer a fully visible note
    // over a fixed aspect ratio; only overflow if no candidate fits the cap.
    const widths = [...new Set([boxWidth, ...[1, 1.4, 2, 2.8, 4].map(ratio =>
      Math.max(1, Math.floor(Math.min(w - inset * 2, Math.sqrt(area * ratio)))) )])];
    const candidates = widths.map(candidate => {
      const limit = Math.max(1, Math.floor(Math.min(h - inset * 2, h * .75, area / candidate)));
      const needed = Math.ceil(measureHeight(candidate) + chromeHeight + 2);
      return {width:candidate, height:Math.min(limit, Math.max(1, needed)),
        maxHeight:limit, needed};
    }).filter(candidate => Number.isFinite(candidate.needed));
    const fits = candidates.filter(candidate => candidate.needed <= candidate.maxHeight);
    // Smallest fitting area avoids a huge empty popup for a short annotation.
    const ranked = fits.length ? fits.sort((a,b) => a.width*a.height-b.width*b.height)
      : candidates.sort((a,b) => b.height/b.needed-a.height/a.needed);
    if (ranked.length) {
      const {needed, ...best} = ranked[0];
      return best;
    }
  }
  return { width: boxWidth, height: boxHeight, maxHeight };
}

// Resolve through the chapter iframe(s), including fixed-layout scaling.
export function footnoteAnchorRect(element, rootWindow) {
  if (!element?.isConnected) return null;
  let rect = element.getBoundingClientRect();
  let win = element.ownerDocument.defaultView;
  while (win && win !== rootWindow) {
    const frame = win.frameElement;
    if (!frame) return null;
    const bounds = frame.getBoundingClientRect();
    const sx = frame.offsetWidth ? bounds.width / frame.offsetWidth : 1;
    const sy = frame.offsetHeight ? bounds.height / frame.offsetHeight : 1;
    rect = {left: bounds.left + (rect.left + frame.clientLeft) * sx,
      right: bounds.left + (rect.right + frame.clientLeft) * sx,
      top: bounds.top + (rect.top + frame.clientTop) * sy,
      bottom: bounds.top + (rect.bottom + frame.clientTop) * sy};
    win = frame.ownerDocument.defaultView;
  }
  return rect;
}

export function footnoteBoxPosition({width, height, boxWidth, boxHeight,
  anchor, left = 0, top = 0}) {
  const inset = Math.min(12, width / 10, height / 10);
  const clamp = (v, min, max) => Math.max(min, Math.min(max, v));
  const right = left + width, bottom = top + height;
  if (!anchor || anchor.right < left || anchor.left > right ||
      anchor.bottom < top || anchor.top > bottom) {
    return {left: left + (width - boxWidth) / 2, top: top + (height - boxHeight) / 2};
  }
  const candidates = [];
  for (const y of [anchor.bottom + 6, anchor.top - 6 - boxHeight]) {
    for (const x of [anchor.right + 6, anchor.left - 6 - boxWidth]) {
      const px = clamp(x, left + inset, right - inset - boxWidth);
      const py = clamp(y, top + inset, bottom - inset - boxHeight);
      const overlap = Math.max(0, Math.min(px + boxWidth, anchor.right) - Math.max(px, anchor.left))
        * Math.max(0, Math.min(py + boxHeight, anchor.bottom) - Math.max(py, anchor.top));
      candidates.push({left:px, top:py, overlap, displacement:Math.abs(px-x)+Math.abs(py-y)});
    }
  }
  candidates.sort((a,b) => a.overlap-b.overlap || a.displacement-b.displacement);
  return {left:candidates[0].left, top:candidates[0].top};
}

export function attachFootnoteSizing(dialog, doc, { desktop = false, sourceElement } = {}) {
  const win = dialog.ownerDocument.defaultView;
  const viewport = win.visualViewport;
  let frame = 0, disposed = false;
  const px = value => Math.max(0, parseFloat(value) || 0);
  const set = (name, value) => {
    const next = `${value}px`;
    if (dialog.style[name] !== next) dialog.style[name] = next;
  };
  const update = () => {
    frame = 0;
    if (disposed || !doc.body) return;
    const bodyStyle = doc.defaultView.getComputedStyle(doc.body);
    const rootStyle = doc.defaultView.getComputedStyle(doc.documentElement);
    const boxStyle = win.getComputedStyle(dialog);
    // Follow actual writing mode, including books opened with direction=auto.
    // A portrait screen alone must not transpose a horizontally written note.
    const vertical = (bodyStyle.writingMode || rootStyle.writingMode || '')
      .startsWith('vertical');
    const blockSize = vertical ? 'width' : 'height';
    const inlineSize = vertical ? 'height' : 'width';
    const blockSides = vertical ? ['Left', 'Right'] : ['Top', 'Bottom'];
    const inlineSides = vertical ? ['Top', 'Bottom'] : ['Left', 'Right'];
    const sum = (style, prefix, sides, suffix = '') =>
      sides.reduce((total, side) => total + px(style[prefix + side + suffix]), 0);
    const range = doc.createRange();
    range.selectNodeContents(doc.body);
    // The iframe/body may retain the previous long note's expanded viewport
    // height. Measure the content range, not scrollHeight, so short notes shrink.
    const contentBlockSize = range.getBoundingClientRect()[blockSize]
      + sum(bodyStyle, 'margin', blockSides)
      + sum(bodyStyle, 'padding', blockSides)
      + sum(rootStyle, 'padding', blockSides);
    const width = viewport?.width || win.innerWidth;
    const height = viewport?.height || win.innerHeight;
    let measureBlockSize;
    if (desktop) {
      // Measure in the same document to retain the book's font and paragraph
      // styles, without resizing the visible note through multiple candidates.
      const clone = doc.body.cloneNode(true);
      clone.setAttribute('aria-hidden', 'true');
      const paddingRatio = sum(rootStyle, 'padding', inlineSides)
        / Math.max(1, vertical ? doc.defaultView.innerHeight : doc.defaultView.innerWidth);
      const chromeInlineSize = sum(boxStyle, 'padding', inlineSides)
        + sum(boxStyle, 'border', inlineSides, 'Width');
      for (const [name,value] of Object.entries({position:'absolute',visibility:'hidden',
        'pointer-events':'none',left:'0',top:'0',width:'auto',height:'auto','min-height':'0','min-width':'0',
        'max-height':'none','max-width':'none',margin:'0','box-sizing':'border-box'}))
        clone.style.setProperty(name,value,'important');
      doc.documentElement.append(clone);
      measureBlockSize = candidate => {
        clone.style.setProperty(inlineSize, `${Math.max(1,(candidate-chromeInlineSize)*(1-Math.min(.8,paddingRatio)))}px`, 'important');
        return clone.getBoundingClientRect()[blockSize]
          + sum(rootStyle, 'padding', blockSides);
      };
      measureBlockSize.dispose = () => clone.remove();
    }
    const chromeBlockSize = sum(boxStyle, 'padding', blockSides)
      + sum(boxStyle, 'border', blockSides, 'Width');
    const size = footnoteBoxSize({ width, height,
      textLength: doc.body.textContent.length,
      fontSize: px(bodyStyle.fontSize) || 16,
      desktop, vertical,
      ...(vertical ? {measureWidth: measureBlockSize, contentWidth: contentBlockSize,
        chromeWidth: chromeBlockSize} : {measureHeight: measureBlockSize,
        contentHeight: contentBlockSize, chromeHeight: chromeBlockSize}),
    });
    measureBlockSize?.dispose();
    set('width', size.width);
    set('height', size.height);
    const position = footnoteBoxPosition({width, height, boxWidth:size.width, boxHeight:size.height,
      anchor:footnoteAnchorRect(sourceElement, win),
      left:viewport?.offsetLeft || 0, top:viewport?.offsetTop || 0});
    dialog.style.transform = 'none';
    set('left', position.left);
    set('top', position.top);
  };
  // The paginator hides its iframe while fonts load. Fit the wrapped text
  // before showing either the popup border or its blurred background.
  const iframe = doc.defaultView.frameElement;
  const schedule = () => {
    if (disposed || frame) return;
    frame = win.requestAnimationFrame(() => {
      update();
      if (!disposed && iframe?.style.visibility !== 'hidden') dialog.style.visibility = '';
    });
  };
  const observer = new win.ResizeObserver(schedule);
  observer.observe(doc.body);
  const mutations = new win.MutationObserver(schedule);
  mutations.observe(doc.body, { childList: true, subtree: true, characterData: true });
  if (iframe?.style.visibility === 'hidden')
    mutations.observe(iframe, { attributes: true, attributeFilter: ['style'] });
  win.addEventListener('resize', schedule);
  viewport?.addEventListener('resize', schedule);
  viewport?.addEventListener('scroll', schedule);
  doc.addEventListener('load', schedule, true);
  doc.fonts?.ready.then(schedule);
  dialog.style.visibility = 'hidden';
  dialog.style.display = 'block';
  update();
  schedule(); // The renderer will have laid out the new width on the next frame.
  return { destroy() {
    disposed = true;
    win.cancelAnimationFrame(frame);
    observer.disconnect(); mutations.disconnect();
    win.removeEventListener('resize', schedule);
    viewport?.removeEventListener('resize', schedule);
    viewport?.removeEventListener('scroll', schedule);
    doc.removeEventListener('load', schedule, true);
  } };
}
