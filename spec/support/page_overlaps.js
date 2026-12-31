// Run inside a page by PageEvidence. Lists text, form fields, buttons, images and map controls
// that are drawn over each other, and links or controls that something else covers. With a CSS
// selector, only what is inside that element is checked, for an opened menu.
//
// Map and globe drawings are left out, because markers and popups sit on top of each other there
// by design.
const root = (rootSelector && document.querySelector(rootSelector)) || document.body;
const IGNORE = '.leaflet-pane, .cesium-widget canvas, script, style, noscript, option';
// Pixels two boxes may share before it counts, so touching borders pass.
const SLACK = 2;

const name = (element) => {
  const classes = typeof element.className === 'string' ? element.className.trim() : '';
  const tag = element.tagName.toLowerCase() + (element.id ? '#' + element.id : '') +
    (classes ? '.' + classes.split(/\s+/).join('.') : '');
  const words = (element.textContent || element.value || element.alt || '').trim().replace(/\s+/g, ' ');
  return `${tag} "${words.slice(0, 30)}"`;
};

const shown = (element) => {
  if (getComputedStyle(element).visibility !== 'visible') return false;
  for (let node = element; node; node = node.parentElement) {
    if (+getComputedStyle(node).opacity === 0) return false;
  }
  return true;
};

// The part of a box that its scrolling or hiding containers let through.
const clipped = (box, element) => {
  let { left, top, right, bottom } = box;
  for (let node = element; node && node !== document.body; node = node.parentElement) {
    const style = getComputedStyle(node);
    if (style.overflowX === 'visible' && style.overflowY === 'visible') continue;
    const edge = node.getBoundingClientRect();
    left = Math.max(left, edge.left);
    top = Math.max(top, edge.top);
    right = Math.min(right, edge.right);
    bottom = Math.min(bottom, edge.bottom);
  }
  return { left, top, right, bottom };
};

// Too small to see, or parked above or left of the page like the skip link.
const onPage = (box) =>
  box.right - box.left >= 2 && box.bottom - box.top >= 2 &&
  box.right > 0 && box.bottom + window.scrollY > 0;

const items = [];
const add = (element, box) => {
  const part = clipped(box, element);
  if (onPage(part)) items.push({ element, ...part });
};

window.scrollTo(0, 0);
const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
for (let node = walker.nextNode(); node; node = walker.nextNode()) {
  const element = node.parentElement;
  if (!node.textContent.trim() || element.closest(IGNORE) || !shown(element)) continue;
  const range = document.createRange();
  range.selectNodeContents(node);
  Array.from(range.getClientRects()).forEach((line) => {
    // A line box is taller than its letters, so trim it before comparing neighbours.
    const trim = line.height * 0.15;
    add(element, { left: line.left, right: line.right, top: line.top + trim, bottom: line.bottom - trim });
  });
}
root.querySelectorAll('input:not([type=hidden]), select, textarea, button, img, iframe, .leaflet-control')
  .forEach((element) => {
    if (!element.closest(IGNORE) && shown(element)) add(element, element.getBoundingClientRect());
  });

const overlaps = [];
for (let i = 0; i < items.length; i += 1) {
  for (let j = i + 1; j < items.length; j += 1) {
    const a = items[i];
    const b = items[j];
    if (a.element.contains(b.element) || b.element.contains(a.element)) continue;
    const width = Math.min(a.right, b.right) - Math.max(a.left, b.left);
    const height = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top);
    if (width > SLACK && height > SLACK) {
      overlaps.push(`${name(a.element)} over ${name(b.element)} by ${Math.round(width)}x${Math.round(height)}px ` +
        `at y=${Math.round(Math.max(a.top, b.top) + window.scrollY)}`);
    }
  }
}

// What a click in the middle of each link or control would reach.
root.querySelectorAll('a[href], button, input:not([type=hidden]), select, textarea, summary')
  .forEach((element) => {
    if (element.closest(IGNORE) || !shown(element) || !onPage(element.getBoundingClientRect())) return;
    element.scrollIntoView({ block: 'center', inline: 'nearest' });
    const box = element.getClientRects()[0];
    if (!box || box.width < 2 || box.height < 2) return;
    const top = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
    if (!top || element.contains(top) || top.contains(element)) return;
    if (top.closest('label') && top.closest('label').control === element) return;
    overlaps.push(`${name(element)} is covered by ${name(top)}`);
  });
window.scrollTo(0, 0);

return Array.from(new Set(overlaps)).slice(0, 25);
