// Asks the browser whether an element is really painted where a reader can see it.
// Loaded by spec/support/on_screen_visibility.rb and run with evaluate_script, so
// the last expression is the result and arguments[0] is the CSS selector.
//
// The element passes only when every painted piece inside it passes: each text
// node that holds more than white space, and each element with no children and
// no text (an image, for example). Text that holds more than white space but gets
// no box at all (font-size: 0, for example) fails, unless display: none takes it
// out of the page: that text is not one of the element's pieces, so a container
// still passes when one child is display: none. Text must have a colour that is
// not fully transparent, and an image must have loaded. A piece passes when, for
// every one of its line boxes:
//   - nothing between it and the element hides it by style (display, visibility,
//     opacity 0);
//   - the whole line box is inside the viewport and inside every ancestor that
//     clips its overflow;
//   - at its left end, centre and right end, the first thing the browser paints
//     there that a reader can see is the piece itself, and no ::before or ::after
//     box of the piece's own element paints over that point. Any other hit is a
//     possible cover, the piece's own descendants included. A hit is looked
//     through when its effective opacity is 0 (or it is visibility: hidden), or
//     when it paints nothing at that point: no background, no border, inset shadow
//     or inward outline whose band holds the point, no replaced content, no text of
//     its own there, and no painting ::before or ::after box there.
//
// Not covered: filters, blend modes, clip-path and masks on a cover, text whose
// colour matches its background, and a cover with an inline
// style="pointer-events: none !important".
(function (selector) {
  'use strict';

  const EDGE_TOLERANCE = 1; // px, for sub-pixel layout
  const END_INSET = 2; // px in from each end of a line box for the end samples

  function describe(node) {
    if (!node || node.nodeType !== Node.ELEMENT_NODE) return String(node);
    const id = node.id ? '#' + node.id : '';
    const classes = node.classList.length ? '.' + Array.from(node.classList).join('.') : '';
    return node.tagName.toLowerCase() + id + classes;
  }

  function hiddenByStyle(node) {
    const style = window.getComputedStyle(node);
    if (style.display === 'none') return 'display: none on ' + describe(node);
    if (style.visibility === 'hidden' || style.visibility === 'collapse') {
      return 'visibility: ' + style.visibility + ' on ' + describe(node);
    }
    if (parseFloat(style.opacity) === 0) return 'opacity: 0 on ' + describe(node);
    return null;
  }

  // From `from` up to and including `stop` (or the root when stop is null).
  function hiddenBetween(from, stop) {
    for (let node = from; node && node.nodeType === Node.ELEMENT_NODE; node = node.parentElement) {
      const reason = hiddenByStyle(node);
      if (reason) return reason;
      if (node === stop) break;
    }
    return null;
  }

  // Whether display: none on `from` or an ancestor up to `stop` takes it out of
  // the page entirely.
  function notRendered(from, stop) {
    for (let node = from; node && node.nodeType === Node.ELEMENT_NODE; node = node.parentElement) {
      if (window.getComputedStyle(node).display === 'none') return true;
      if (node === stop) break;
    }
    return false;
  }

  function effectiveOpacity(node) {
    let opacity = 1;
    for (let current = node; current && current.nodeType === Node.ELEMENT_NODE; current = current.parentElement) {
      opacity *= parseFloat(window.getComputedStyle(current).opacity);
    }
    return opacity;
  }

  // A ::before or ::after box that is drawn (content set, not display: none).
  function drawnPseudos(node) {
    return ['::before', '::after'].map((pseudo) => window.getComputedStyle(node, pseudo)).filter((style) => {
      return style.content && style.content !== 'none' && style.content !== 'normal' && style.display !== 'none';
    });
  }

  function pseudoSeen(style) {
    return parseFloat(style.opacity) > 0 && style.visibility !== 'hidden' && style.visibility !== 'collapse';
  }

  // Computed colours come back as rgb(r, g, b) or rgba(r, g, b, a). Only a fourth
  // value of 0 (or the keyword transparent) makes a colour invisible.
  function transparentColor(color) {
    if (!color || color === 'transparent') return true;
    const parts = color.match(/^rgba?\(([^)]*)\)$/);
    if (!parts) return false;
    const values = parts[1].split(/[\s,/]+/).filter(Boolean);
    return values.length === 4 && parseFloat(values[3]) === 0;
  }

  // Whether text drawn in this style shows: its colour (or the WebKit text fill
  // that overrides it) is not fully transparent.
  function textColorShows(style) {
    const fill = style.webkitTextFillColor;
    return !transparentColor(fill && fill !== style.color ? fill : style.color);
  }

  // Whether a box's own style draws anything: a background colour or image, a
  // border, a shadow or an outline. Text and replaced content are checked apart.
  // Used for ::before and ::after boxes, whose geometry the page can't measure.
  function boxPaints(style) {
    if (!transparentColor(style.backgroundColor) || style.backgroundImage !== 'none') return true;
    if (style.boxShadow !== 'none') return true;
    if (['Top', 'Right', 'Bottom', 'Left'].some((side) => drawnSide(style, side))) return true;
    return parseFloat(style.outlineWidth) > 0 && style.outlineStyle !== 'none' && !transparentColor(style.outlineColor);
  }

  // A drawn ::before or ::after that a reader could see: it is not transparent,
  // and it has a painted box or text content of its own.
  function pseudoPaints(style) {
    if (!pseudoSeen(style)) return false;
    if (boxPaints(style)) return true;
    return /^["'].+["']$/.test(style.content) || style.content.startsWith('url(');
  }

  const REPLACED = ['IMG', 'VIDEO', 'CANVAS', 'IFRAME', 'OBJECT', 'EMBED', 'INPUT', 'SELECT', 'TEXTAREA', 'PICTURE'];

  function textOfItsOwnAt(node, point) {
    return Array.from(node.childNodes).some((child) => {
      if (child.nodeType !== Node.TEXT_NODE || child.textContent.trim() === '') return false;
      const range = document.createRange();
      range.selectNodeContents(child);
      return Array.from(range.getClientRects()).some((box) => {
        return point.x >= box.left && point.x <= box.right && point.y >= box.top && point.y <= box.bottom;
      });
    });
  }

  function drawnSide(style, side) {
    return parseFloat(style['border' + side + 'Width']) > 0 &&
      style['border' + side + 'Style'] !== 'none' && style['border' + side + 'Style'] !== 'hidden' &&
      !transparentColor(style['border' + side + 'Color']);
  }

  // Whether an element's own box draws anything at a point. A background fills the
  // whole box. A border, an inset shadow or an outline drawn inward (negative
  // outline-offset) draws only a band along the edges, so the point must be in it.
  // An outer shadow and an ordinary outline sit outside the box, where the hit test
  // never reports the element.
  function boxPaintsAt(node, style, point) {
    if (!transparentColor(style.backgroundColor) || style.backgroundImage !== 'none') return true;
    const rect = node.getBoundingClientRect();
    const fromEdge = Math.min(point.x - rect.left, rect.right - point.x, point.y - rect.top, rect.bottom - point.y);
    const width = { Top: point.y - rect.top, Bottom: rect.bottom - point.y, Left: point.x - rect.left, Right: rect.right - point.x };
    const inBorder = Object.keys(width).some((side) => {
      return drawnSide(style, side) && width[side] < parseFloat(style['border' + side + 'Width']);
    });
    if (inBorder) return true;
    if (/inset/.test(style.boxShadow)) {
      const reach = Math.max(...(style.boxShadow.match(/-?[\d.]+px/g) || ['0px']).map((value) => Math.abs(parseFloat(value))));
      if (fromEdge < reach) return true;
    }
    const outlineInset = -parseFloat(style.outlineOffset);
    if (outlineInset > 0 && parseFloat(style.outlineWidth) > 0 && style.outlineStyle !== 'none' &&
        !transparentColor(style.outlineColor)) {
      return fromEdge < outlineInset && fromEdge >= outlineInset - parseFloat(style.outlineWidth);
    }
    return false;
  }

  // The hit test names an element's ::before and ::after boxes as the element
  // itself. To find out whether one of them is at a point, the element alone stops
  // taking the pointer while its pseudo boxes keep it: if the element is still hit,
  // a pseudo box is there. `painting` lists the pseudo styles to count.
  function pseudoAt(node, point, painting) {
    if (painting.length === 0) return false;
    node.setAttribute('data-onscreen-probe', '');
    try {
      return document.elementsFromPoint(point.x, point.y).includes(node);
    } finally {
      node.removeAttribute('data-onscreen-probe');
    }
  }

  // Whether an element paints anything at a point: its own box, replaced content,
  // its own text there, or one of its ::before or ::after boxes there.
  function paintsAt(node, point) {
    if (REPLACED.includes(node.tagName) || node instanceof SVGElement) return true;
    if (boxPaintsAt(node, window.getComputedStyle(node), point)) return true;
    if (pseudoAt(node, point, drawnPseudos(node).filter(pseudoPaints))) return true;
    return textColorShows(window.getComputedStyle(node)) && textOfItsOwnAt(node, point);
  }

  // Whether a hit from elementsFromPoint is something a reader sees. A hit on an
  // ancestor of the piece, listed above the piece, can only come from one of the
  // ancestor's ::before or ::after boxes, so whether they paint decides.
  function hitSeen(hit, piece, point) {
    if (effectiveOpacity(hit) === 0) return false;
    if (hit.contains(piece)) {
      const pseudos = drawnPseudos(hit);
      if (pseudos.length > 0) return pseudos.some(pseudoPaints);
    }
    return paintsAt(hit, point);
  }

  // elementsFromPoint names an element's ::before and ::after boxes as the element
  // itself, so a hit on the piece's own element can be an overlay it draws over its
  // text. To tell them apart, the element alone stops taking the pointer while its
  // pseudo boxes keep it: if the element is still hit, a pseudo box is at the point.
  function pseudoCovers(node, point) {
    const painting = drawnPseudos(node).filter(pseudoPaints).filter((style) => {
      return !(style.position !== 'static' && parseInt(style.zIndex, 10) < 0);
    });
    return pseudoAt(node, point, painting);
  }

  // The boxes that clip a piece: for text, its own element and up; for an
  // element, its parent and up (an element's overflow clips its content, not itself).
  function clippingAncestors(first) {
    const clips = [];
    for (let current = first; current && current !== document.documentElement; current = current.parentElement) {
      const style = window.getComputedStyle(current);
      if (style.overflowX !== 'visible' || style.overflowY !== 'visible') clips.push(current);
    }
    return clips;
  }

  // The area inside an element's borders, in viewport coordinates.
  function clipRect(node) {
    const rect = node.getBoundingClientRect();
    const left = rect.left + node.clientLeft;
    const top = rect.top + node.clientTop;
    return { left: left, top: top, right: left + node.clientWidth, bottom: top + node.clientHeight };
  }

  function inside(box, area) {
    return box.left >= area.left - EDGE_TOLERANCE && box.top >= area.top - EDGE_TOLERANCE &&
      box.right <= area.right + EDGE_TOLERANCE && box.bottom <= area.bottom + EDGE_TOLERANCE;
  }

  function samplePoints(box) {
    const y = box.top + box.height / 2;
    const inset = Math.min(END_INSET, box.width / 2);
    return [box.left + inset, box.left + box.width / 2, box.right - inset].map((x) => ({ x: x, y: y }));
  }

  function lineBoxesOf(rects) {
    return Array.from(rects).filter((box) => box.width >= 1 && box.height >= 1);
  }

  const element = document.querySelector(selector);
  if (!element) return { found: false, visible: false, reason: 'no element matches ' + selector };

  // Scroll the window only. scrollIntoView would also scroll a box with
  // overflow: hidden, which a reader can't do, and so reveal a clipped credit.
  const start = element.getBoundingClientRect();
  window.scrollBy({ top: start.top + start.height / 2 - window.innerHeight / 2, behavior: 'instant' });

  const ownHidden = hiddenBetween(element, null);
  if (ownHidden) return { found: true, visible: false, reason: ownHidden };

  const rect = element.getBoundingClientRect();
  if (rect.width < 1 || rect.height < 1) {
    return { found: true, visible: false, reason: 'size ' + rect.width + 'x' + rect.height };
  }

  const viewport = {
    left: 0,
    top: 0,
    right: Math.min(document.documentElement.clientWidth, window.innerWidth),
    bottom: Math.min(document.documentElement.clientHeight, window.innerHeight)
  };
  if (rect.right <= 0 || rect.bottom <= 0 || rect.left >= viewport.right || rect.top >= viewport.bottom) {
    return { found: true, visible: false, reason: 'outside the ' + viewport.right + 'x' + viewport.bottom + ' viewport' };
  }

  // The painted pieces: text with more than white space, and elements with no
  // child elements and no text of their own (images, icons).
  const pieces = [];
  const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
  for (let node = walker.currentNode; node; node = walker.nextNode()) {
    if (node.nodeType === Node.TEXT_NODE) {
      if (node.textContent.trim() === '') continue;
      const range = document.createRange();
      range.selectNodeContents(node);
      const boxes = lineBoxesOf(range.getClientRects());
      // Text under display: none isn't rendered at all, so it isn't one of the
      // element's painted pieces. Any other text with no box is a missing piece.
      if (boxes.length === 0 && notRendered(node.parentElement, element)) continue;
      pieces.push({ text: true, owner: node.parentElement, clipFrom: node.parentElement, label: JSON.stringify(node.textContent.trim().slice(0, 40)), boxes: boxes });
    } else if (node.childElementCount === 0 && node.textContent.trim() === '') {
      const boxes = lineBoxesOf(node.getClientRects());
      if (boxes.length > 0) pieces.push({ owner: node, clipFrom: node.parentElement, label: describe(node), boxes: boxes });
    }
  }
  if (pieces.length === 0) pieces.push({ owner: element, clipFrom: element.parentElement, label: describe(element), boxes: [rect] });

  // elementsFromPoint skips anything with pointer-events: none, so an opaque
  // cover that ignores the pointer would be looked through. Turn pointer events
  // on everywhere while hit-testing, so the test goes by what is drawn. A page's
  // own !important rule with a more specific selector would beat a plain `*`, so
  // every rule here carries the specificity of ten ids: :is() takes that of its
  // most specific argument, even one that matches nothing. Only an inline
  // style="pointer-events: none !important" still wins.
  const ANY = ':is(' + '#onscreen-probe-none'.repeat(10) + ', *)';
  const forcePointer = document.createElement('style');
  forcePointer.textContent = ANY + ', ' + ANY + '::before, ' + ANY + '::after { pointer-events: auto !important; }' +
    ANY + '[data-onscreen-probe] { pointer-events: none !important; }' +
    ANY + '[data-onscreen-probe]::before, ' + ANY + '[data-onscreen-probe]::after { pointer-events: auto !important; }';
  document.head.appendChild(forcePointer);

  function pieceProblem(piece) {
    const hidden = piece.owner === element ? null : hiddenBetween(piece.owner, element);
    if (hidden) return piece.label + ' hidden by ' + hidden;
    if (piece.boxes.length === 0) return piece.label + ' has no painted box';
    if (piece.text && !textColorShows(window.getComputedStyle(piece.owner))) {
      return piece.label + ' has a transparent text colour';
    }
    if (piece.owner.tagName === 'IMG' && !(piece.owner.complete && piece.owner.naturalWidth > 0)) {
      return piece.label + ' has no loaded image';
    }
    const clips = clippingAncestors(piece.clipFrom);
    for (const box of piece.boxes) {
      // Clipping first: text cut off by a box often also runs past the viewport,
      // and the box doing the cutting is the more useful reason.
      const clip = clips.find((ancestor) => !inside(box, clipRect(ancestor)));
      if (clip) return piece.label + ' clipped by ' + describe(clip);
      if (!inside(box, viewport)) return piece.label + ' runs outside the viewport';
      for (const point of samplePoints(box)) {
        // The piece itself must be the first thing a reader sees at the point. A
        // hit on one of the owner's descendants is a possible cover like any other
        // (a positioned child drawn over the owner's own text, for example).
        const hits = document.elementsFromPoint(point.x, point.y);
        const seen = hits.find((hit) => hit === piece.owner || hitSeen(hit, piece.owner, point));
        if (seen !== piece.owner) return piece.label + ' covered by ' + describe(seen || null);
        if (pseudoCovers(piece.owner, point)) return piece.label + ' covered by a pseudo-element of ' + describe(piece.owner);
      }
    }
    return null;
  }

  let problem = null;
  try {
    for (const piece of pieces) {
      problem = pieceProblem(piece);
      if (problem) break;
    }
  } finally {
    forcePointer.remove();
  }
  if (problem) return { found: true, visible: false, reason: problem };

  return { found: true, visible: true, reason: '' };
})(arguments[0])
