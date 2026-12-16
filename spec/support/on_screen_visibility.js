// Asks the browser whether an element is really painted where a reader can see it.
// Loaded by spec/support/on_screen_visibility.rb and run with evaluate_script, so
// the last expression is the result and arguments[0] is the CSS selector.
//
// The element passes only when every painted piece inside it passes: each text
// node that holds more than white space, and each element with no children and
// no text (an image, for example). A piece passes when, for every one of its line
// boxes:
//   - nothing between it and the element hides it by style (display, visibility,
//     opacity 0);
//   - the whole line box is inside the viewport and inside every ancestor that
//     clips its overflow;
//   - at its left end, centre and right end, the first thing the browser paints
//     there that a reader can see is the piece itself. A hit with an effective
//     opacity of 0 (or visibility: hidden) is looked through.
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

  // Whether a hit from elementsFromPoint is something a reader sees. A hit on an
  // ancestor of the piece, listed above the piece, can only come from one of the
  // ancestor's ::before or ::after boxes, so their own opacity decides.
  function hitSeen(hit, piece) {
    if (effectiveOpacity(hit) === 0) return false;
    if (hit.contains(piece)) {
      const pseudos = drawnPseudos(hit);
      if (pseudos.length > 0) return pseudos.some(pseudoSeen);
    }
    return true;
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
      if (boxes.length > 0) pieces.push({ owner: node.parentElement, clipFrom: node.parentElement, label: JSON.stringify(node.textContent.trim().slice(0, 40)), boxes: boxes });
    } else if (node.childElementCount === 0 && node.textContent.trim() === '') {
      const boxes = lineBoxesOf(node.getClientRects());
      if (boxes.length > 0) pieces.push({ owner: node, clipFrom: node.parentElement, label: describe(node), boxes: boxes });
    }
  }
  if (pieces.length === 0) pieces.push({ owner: element, clipFrom: element.parentElement, label: describe(element), boxes: [rect] });

  // elementsFromPoint skips anything with pointer-events: none, so an opaque
  // cover that ignores the pointer would be looked through. Turn pointer events
  // on everywhere while hit-testing, so the test goes by what is drawn.
  const forcePointer = document.createElement('style');
  forcePointer.textContent = '*, *::before, *::after { pointer-events: auto !important; }';
  document.head.appendChild(forcePointer);

  function pieceProblem(piece) {
    const hidden = piece.owner === element ? null : hiddenBetween(piece.owner, element);
    if (hidden) return piece.label + ' hidden by ' + hidden;
    const clips = clippingAncestors(piece.clipFrom);
    for (const box of piece.boxes) {
      // Clipping first: text cut off by a box often also runs past the viewport,
      // and the box doing the cutting is the more useful reason.
      const clip = clips.find((ancestor) => !inside(box, clipRect(ancestor)));
      if (clip) return piece.label + ' clipped by ' + describe(clip);
      if (!inside(box, viewport)) return piece.label + ' runs outside the viewport';
      for (const point of samplePoints(box)) {
        const hits = document.elementsFromPoint(point.x, point.y);
        const seen = hits.find((hit) => hit === piece.owner || piece.owner.contains(hit) || hitSeen(hit, piece.owner));
        if (!seen || !(seen === piece.owner || piece.owner.contains(seen))) {
          return piece.label + ' covered by ' + describe(seen || null);
        }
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
