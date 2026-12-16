# frozen_string_literal: true

# Asks the browser whether an element is really painted where a reader can see it.
#
# Capybara's own visibility check only looks at display and visibility. A credit can
# still be unreadable when CSS sets opacity to 0, shrinks it to nothing, moves it off
# the page, clips it, or when another element is drawn on top of it. This check scrolls
# the window to the element, walks its ancestors' computed styles, measures it, and asks the
# browser which element is on top at the centre of each line box of its painted leaves,
# with pointer events turned on so a cover that ignores the pointer still counts.
module OnScreenVisibility
  Report = Struct.new(:found, :visible, :reason, keyword_init: true) do
    def to_s
      visible ? 'painted on screen' : "not painted on screen (#{reason})"
    end
  end

  SCRIPT = <<~JS
    (function (selector) {
      function describe(node) {
        if (!node || node.nodeType !== 1) return String(node);
        const id = node.id ? '#' + node.id : '';
        const classes = node.classList.length ? '.' + Array.from(node.classList).join('.') : '';
        return node.tagName.toLowerCase() + id + classes;
      }

      const element = document.querySelector(selector);
      if (!element) return { found: false, visible: false, reason: 'no element matches ' + selector };

      // Scroll the window only. scrollIntoView would also scroll a box with
      // overflow: hidden, which a reader can't do, and so reveal a clipped credit.
      const start = element.getBoundingClientRect();
      window.scrollBy({ top: start.top + start.height / 2 - window.innerHeight / 2, behavior: 'instant' });

      for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
        const style = window.getComputedStyle(node);
        if (style.display === 'none') return { found: true, visible: false, reason: 'display: none on ' + describe(node) };
        if (style.visibility === 'hidden' || style.visibility === 'collapse') {
          return { found: true, visible: false, reason: 'visibility: ' + style.visibility + ' on ' + describe(node) };
        }
        if (parseFloat(style.opacity) === 0) return { found: true, visible: false, reason: 'opacity: 0 on ' + describe(node) };
      }

      const rect = element.getBoundingClientRect();
      if (rect.width < 1 || rect.height < 1) {
        return { found: true, visible: false, reason: 'size ' + rect.width + 'x' + rect.height };
      }

      const viewportWidth = Math.min(document.documentElement.clientWidth, window.innerWidth);
      const viewportHeight = Math.min(document.documentElement.clientHeight, window.innerHeight);
      if (rect.right <= 0 || rect.bottom <= 0 || rect.left >= viewportWidth || rect.top >= viewportHeight) {
        return { found: true, visible: false, reason: 'outside the ' + viewportWidth + 'x' + viewportHeight + ' viewport' };
      }

      // Hidden-by-style check for a leaf, from the leaf up to the element. The walk
      // above covers the element and its ancestors; this covers what is inside it,
      // such as a fully transparent logo image inside a visible container.
      function hiddenInside(leaf) {
        for (let node = leaf; node && node !== element; node = node.parentElement) {
          const style = window.getComputedStyle(node);
          if (style.display === 'none') return 'display: none on ' + describe(node);
          if (style.visibility === 'hidden' || style.visibility === 'collapse') {
            return 'visibility: ' + style.visibility + ' on ' + describe(node);
          }
          if (parseFloat(style.opacity) === 0) return 'opacity: 0 on ' + describe(node);
        }
        return null;
      }

      // An inline element's centre can fall in a gap between its children, or,
      // when it wraps, beside its line boxes, where the browser reports the parent.
      // So the check works per painted leaf (the element itself when it has no
      // child elements) and per line box (getClientRects). A leaf counts as painted
      // only when every one of its line boxes is on top, so a credit whose second
      // line is clipped fails. The element passes when at least one leaf is painted.
      const lineBoxes = (node) => Array.from(node.getClientRects()).filter((box) => box.width >= 1 && box.height >= 1);
      const paintedLeaves = [element, ...element.querySelectorAll('*')].filter((node) => {
        return node.childElementCount === 0 && lineBoxes(node).length > 0;
      });
      const leaves = paintedLeaves.length > 0 ? paintedLeaves : [element];

      // elementFromPoint skips anything with pointer-events: none, so an opaque
      // cover that ignores the pointer would be looked through. Turn pointer
      // events on everywhere while hit-testing, so the test goes by what is drawn.
      const forcePointer = document.createElement('style');
      forcePointer.textContent = '*, *::before, *::after { pointer-events: auto !important; }';
      document.head.appendChild(forcePointer);
      let reason = '';
      let anyLeafPainted = false;
      try {
        anyLeafPainted = leaves.some((leaf) => {
          const hidden = hiddenInside(leaf);
          if (hidden) {
            reason = hidden;
            return false;
          }
          const boxes = lineBoxes(leaf);
          return (boxes.length > 0 ? boxes : [leaf.getBoundingClientRect()]).every((box) => {
            const x = Math.min(Math.max(box.left + box.width / 2, 0), viewportWidth - 1);
            const y = Math.min(Math.max(box.top + box.height / 2, 0), viewportHeight - 1);
            const topmost = document.elementFromPoint(x, y);
            if (topmost !== null && (topmost === leaf || leaf.contains(topmost))) return true;
            reason = 'covered by ' + describe(topmost);
            return false;
          });
        });
      } finally {
        forcePointer.remove();
      }
      if (!anyLeafPainted) return { found: true, visible: false, reason: reason };

      return { found: true, visible: true, reason: '' };
    })(arguments[0])
  JS

  module_function

  def report(page, selector)
    result = page.evaluate_script(SCRIPT, selector)
    Report.new(found: result['found'], visible: result['visible'], reason: result['reason'])
  end
end

RSpec::Matchers.define :be_painted_on_screen do
  match do |selector|
    @report = OnScreenVisibility.report(page, selector)
    @report.visible
  end

  failure_message do |selector|
    "expected #{selector} to be painted on screen, but it was #{@report}"
  end

  failure_message_when_negated do |selector|
    "expected #{selector} not to be painted on screen, but it was"
  end
end
