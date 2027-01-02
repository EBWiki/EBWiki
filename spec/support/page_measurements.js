// Run inside a page by PageEvidence. Returns the declared fonts, font load failures, colour pairs, small text, small targets,
// dark fills and sideways overflow of what is rendered now.
const parse = (value) => {
  const parts = value.match(/[\d.]+/g);
  if (!parts) return [0, 0, 0, 0];
  return [+parts[0], +parts[1], +parts[2], parts.length > 3 ? +parts[3] : 1];
};
const over = (top, bottom) =>
  [0, 1, 2].map((i) => top[i] * top[3] + bottom[i] * (1 - top[3])).concat(1);
const background = (element) => {
  const layers = [];
  for (let node = element; node; node = node.parentElement) {
    const colour = parse(getComputedStyle(node).backgroundColor);
    if (colour[3] > 0) layers.push(colour);
    if (colour[3] >= 1) break;
  }
  return layers.reverse().reduce((under, layer) => over(layer, under), [255, 255, 255, 1]);
};
const hex = (colour) =>
  '#' + colour.slice(0, 3).map((v) => Math.round(v).toString(16).padStart(2, '0')).join('').toUpperCase();
const luminance = (colour) => {
  const channel = (value) => {
    const v = value / 255;
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * channel(colour[0]) + 0.7152 * channel(colour[1]) + 0.0722 * channel(colour[2]);
};
const ratio = (a, b) => {
  const [light, dark] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (light + 0.05) / (dark + 0.05);
};
const opacity = (element) => {
  let total = 1;
  for (let node = element; node; node = node.parentElement) total *= +getComputedStyle(node).opacity;
  return total;
};
const visible = (element) => {
  const box = element.getBoundingClientRect();
  if (box.width < 2 || box.height < 2 || box.right <= 0 || box.bottom + window.scrollY <= 0) return false;
  return getComputedStyle(element).visibility === 'visible' && opacity(element) > 0;
};
const label = (element) => {
  const classes = typeof element.className === 'string' ? element.className.trim() : '';
  return element.tagName.toLowerCase() + (element.id ? '#' + element.id : '') +
    (classes ? '.' + classes.split(/\s+/).join('.') : '');
};

const result = { declaredFonts: {}, fontFailures: [], pairs: {}, smallText: [], smallTargets: [], creditTargets: [], darkFills: [], overflow: [] };

const addPair = (element, colour, size, weight, sample) => {
  const under = background(element);
  const alpha = colour[3] * opacity(element);
  const shown = over([colour[0], colour[1], colour[2], alpha], under);
  const large = size >= 24 || (size >= 18.66 && weight >= 700);
  const key = [hex(shown), hex(under), large ? 'large' : 'text'].join(' ');
  if (!result.pairs[key]) {
    result.pairs[key] = {
      ratio: Math.round(ratio(shown, under) * 100) / 100,
      needs: large ? 3 : 4.5,
      element: label(element),
      sample: sample.slice(0, 40)
    };
  }
};

document.querySelectorAll('body *').forEach((element) => {
  if (['SCRIPT', 'STYLE', 'NOSCRIPT', 'OPTION'].includes(element.tagName) || !visible(element)) return;
  const style = getComputedStyle(element);
  const size = parseFloat(style.fontSize);
  const weight = parseInt(style.fontWeight, 10);
  let text = Array.from(element.childNodes)
    .filter((node) => node.nodeType === Node.TEXT_NODE)
    .map((node) => node.textContent.trim())
    .join(' ')
    .trim();
  if (element.matches('input[type=submit], input[type=button]')) text = element.value;
  if (element.matches('input, textarea') && element.placeholder && !element.value) {
    const placeholder = getComputedStyle(element, '::placeholder');
    addPair(element, parse(placeholder.color), size, weight, element.placeholder);
  }
  if (text) {
    // The first family the CSS asks for, not the font Chrome drew with.
    const family = style.fontFamily.split(',')[0].replace(/["']/g, '');
    result.declaredFonts[family] = (result.declaredFonts[family] || 0) + 1;
    addPair(element, parse(style.color), size, weight, text);
    if (size < 15) result.smallText.push(`${size}px ${label(element)} "${text.slice(0, 40)}"`);
  }
  const fill = parse(style.backgroundColor);
  const box = element.getBoundingClientRect();
  if (fill[3] > 0.5 && luminance(fill) < 0.03 && box.width * box.height > 2000) {
    result.darkFills.push(`${hex(fill)} ${label(element)} ${Math.round(box.width)}x${Math.round(box.height)}`);
  }
  if (box.right > window.innerWidth + 1 && !element.closest('.leaflet-container')) {
    result.overflow.push(`${Math.round(box.right)}px ${label(element)}`);
  }
  // Custom controls count too: help icons, chosen-item removal marks, calendar cells and arrows.
  if (element.matches('a[href], button, input:not([type=hidden]), select, textarea, summary, ' +
      '[role=button], img[data-toggle=popover], [data-action], .select2-selection__choice__remove, ' +
      '.select2-results__option[aria-selected]') &&
      !element.matches('.disabled')) {
    // The map credits are lines of small print that the map libraries draw over the map. They are
    // listed apart and checked by address, even when words sit beside them.
    const credit = element.closest(
      '.leaflet-control-attribution, .cesium-widget-credits, .cesium-viewer-bottom, [class*="cesium-credit"], .ebwiki-map-credit');
    // Only a link with words right beside it is part of a sentence. Punctuation alone does not count.
    const inProse = !credit && element.tagName === 'A' && style.display === 'inline' &&
      [element.previousSibling, element.nextSibling].some((node) =>
        node && node.nodeType === Node.TEXT_NODE && /\p{L}{2}/u.test(node.textContent));
    // A checkbox or radio button is also pressed through the label around it.
    const wrapper = element.matches('input[type=checkbox], input[type=radio]') && element.closest('label');
    const target = wrapper ? wrapper.getBoundingClientRect() : box;
    if (!inProse && (target.width < 43.5 || target.height < 43.5)) {
      const name = (element.textContent || element.value || '').trim().slice(0, 30);
      (credit ? result.creditTargets : result.smallTargets)
        .push(`${Math.round(target.width)}x${Math.round(target.height)} ${label(element)} "${name}"` +
          (credit ? ` ${element.getAttribute('href')}` : ''));
    }
  }
});

// Stored pictures and case photos from any host that did not load.
result.brokenUploads = Array.from(document.querySelectorAll(
  'img[src*="/uploads/"], .ebwiki-case-record img, .ebwiki-case__portrait img'))
  .filter((image) => !image.complete || image.naturalWidth === 0)
  .map((image) => image.getAttribute('src'));
// Any picture that did not load and is still drawn, which shows as a broken image mark.
result.brokenImages = Array.from(document.images)
  .filter((image) => image.complete && image.naturalWidth === 0 && visible(image))
  .map((image) => `broken image ${label(image)} ${image.getAttribute('src')}`);
// Web fonts that failed to load, so a fallback was drawn instead.
document.fonts.forEach((face) => {
  if (face.status === 'error') result.fontFailures.push(face.family);
});
result.scrollWidth = document.documentElement.scrollWidth;
result.viewportWidth = window.innerWidth;
result.overflow = result.overflow.slice(0, 15);
return result;
