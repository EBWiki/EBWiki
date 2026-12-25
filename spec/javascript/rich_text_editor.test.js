const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const scriptPath = path.join(__dirname, '../../app/assets/javascripts/rich_text_editor.js');
const scriptSource = fs.readFileSync(scriptPath, 'utf8');

function makeFakeTemplate() {
  let currentHtml = '';
  const template = {
    get innerHTML() {
      return currentHtml;
    },
    set innerHTML(value) {
      currentHtml = String(value);
    },
    content: {
      get textContent() {
        return currentHtml.split(/<[^>]*>/).join('');
      },
      querySelectorAll(selector) {
        assert.equal(selector, 'img, [data-trix-attachment]');
        const matches = [];
        const figurePattern = /<figure\b[^>]*\bdata-trix-attachment\b[^>]*>[\s\S]*?<\/figure>/gi;
        const imgPattern = /<img\b[^>]*>/gi;
        for (const pattern of [figurePattern, imgPattern]) {
          const found = currentHtml.match(pattern) || [];
          for (const snippet of found) {
            matches.push({
              remove() {
                currentHtml = currentHtml.replace(snippet, '');
              },
            });
          }
        }
        return matches;
      },
    },
  };
  return template;
}

function loadGuard() {
  const listeners = new Map();
  const fakeDocument = {
    addEventListener(type, fn) {
      listeners.set(type, fn);
    },
    createElement(tag) {
      assert.equal(tag, 'template');
      return makeFakeTemplate();
    },
  };
  const microtasks = [];
  const queueMicrotask = (task) => microtasks.push(task);
  vm.runInNewContext(scriptSource, { document: fakeDocument, WeakMap, Map, queueMicrotask });
  return {
    runMicrotasks() {
      while (microtasks.length) microtasks.shift()();
    },
    dispatch(type, event) {
      const fn = listeners.get(type);
      assert.ok(fn, `expected listener for ${type}`);
      fn(event);
    },
  };
}

function makeAttachment(url, list) {
  const attachment = {
    removed: false,
    getURL() {
      return url;
    },
    remove() {
      attachment.removed = true;
      const idx = list.indexOf(attachment);
      if (idx !== -1) list.splice(idx, 1);
    },
  };
  return attachment;
}

function makeEditor(initialUrls) {
  const attachments = [];
  for (const url of initialUrls) {
    attachments.push(makeAttachment(url, attachments));
  }
  const target = {
    editor: {
      getDocument() {
        return {
          getAttachments() {
            return attachments.slice();
          },
        };
      },
    },
  };
  return { target, attachments };
}

test('blocks pasted attachments with Object.prototype property names like __proto__ and constructor', () => {
  const guard = loadGuard();
  const { target, attachments } = makeEditor([]);

  guard.dispatch('trix-initialize', { target });

  for (const dangerousUrl of ['__proto__', 'constructor', 'toString', 'hasOwnProperty']) {
    const pasted = makeAttachment(dangerousUrl, attachments);
    attachments.push(pasted);
    guard.dispatch('trix-attachment-add', { target, attachment: pasted });
    assert.equal(pasted.removed, true, `expected ${dangerousUrl} to be removed`);
  }
  assert.equal(attachments.length, 0);
});

test('allows restoring a single stored __proto__ attachment via undo but blocks a duplicate paste', () => {
  const guard = loadGuard();
  const { target, attachments } = makeEditor(['__proto__']);

  guard.dispatch('trix-initialize', { target });

  // Simulate undo restoring the 1 stored copy
  const restored = attachments[0];
  guard.dispatch('trix-attachment-add', { target, attachment: restored });
  assert.equal(restored.removed, false);

  // Simulate pasting a second copy of __proto__
  const duplicate = makeAttachment('__proto__', attachments);
  attachments.push(duplicate);
  guard.dispatch('trix-attachment-add', { target, attachment: duplicate });
  assert.equal(duplicate.removed, true);
  assert.equal(attachments.length, 1);
});

test('strips images and Trix attachments from pasted HTML in trix-before-paste', () => {
  const guard = loadGuard();
  const paste = {
    type: 'text/html',
    html: '<p>Keep this text <img src="https://example.com/a.png"></p><figure data-trix-attachment="{}"><caption>cap</caption></figure>',
  };

  guard.dispatch('trix-before-paste', { paste });
  assert.equal(paste.html, '<p>Keep this text </p>');
});

function pasteEvent({ html = '', text = '', url = '', files = [] }) {
  const calls = [];
  return {
    calls,
    target: { closest: () => ({}) },
    clipboardData: { files, getData: (type) => ({ 'text/html': html, 'text/plain': text, URL: url })[type] || '' },
    preventDefault: () => calls.push('preventDefault'),
    stopImmediatePropagation: () => calls.push('stop'),
  };
}

test('cancels a paste that holds only an image or file, so the selection stays', () => {
  const guard = loadGuard();
  const img = '<img src="https://example.com/a.png">';
  for (const clipboard of [{ html: img }, { html: img, files: [{}] }, { files: [{}] }, { html: `${img}\u200B`, text: '\u200B' },
    { html: `${img}&#x200B;&zwnj;&#xA0;`, text: '\u200B\u200C\u00A0' }, { html: '<img alt="a > b" src="a.png">' },
    { html: `<meta charset="utf-8"><!--StartFragment--><style>p{}</style>&nbsp;${img}` },
    { html: '<figure data-trix-attachment="{}"></figure>', text: '\uFFFC' }]) {
    const event = pasteEvent(clipboard);
    guard.dispatch('paste', event);
    assert.deepEqual(event.calls, ['preventDefault', 'stop']);
  }
});

test('lets pastes with text or a link through to Trix', () => {
  const guard = loadGuard();
  for (const clipboard of [
    { html: '<p>Words <img src="a.png"></p>', text: 'Words' },
    { html: '<p>Words</p>', text: 'Words' },
    { text: 'Words', files: [{}] },
    { html: '<p xmlns:o="urn:schemas-microsoft-com:office:office">Words</p>', text: 'Words', files: [{}] },
    { html: '<figure title="data-trix-attachment">Words</figure>', text: 'Words' },
    { url: 'https://example.com', files: [{}] },
  ]) {
    const event = pasteEvent(clipboard);
    guard.dispatch('paste', event);
    assert.deepEqual(event.calls, []);
  }
});

test('inserts the plain text when Trix would take the file and drop it', () => {
  const guard = loadGuard();
  const event = pasteEvent({ html: '<table><td>Words</td></table>', text: 'Words\r\nmore', files: [{}] });
  const inserted = [];
  const editor = {
    recordUndoEntry: (name) => inserted.push(name),
    insertString: (string) => inserted.push(string),
  };
  event.target = { closest: () => ({ editor }) };
  guard.dispatch('paste', event);
  assert.deepEqual(event.calls, ['preventDefault', 'stop']);
  assert.deepEqual(inserted, ['Paste', 'Words\nmore']);
});

test('keeps the words when stripping an attachment would leave nothing', () => {
  const guard = loadGuard();
  const paste = {
    type: 'text/html',
    html: '<figure data-trix-attachment="{}"><figcaption>report.pdf</figcaption></figure>',
    dataTransfer: { getData: (type) => (type === 'text/plain' ? 'report.pdf <draft> & notes' : '') },
  };
  guard.dispatch('trix-before-paste', { paste });
  assert.equal(paste.html, 'report.pdf &lt;draft&gt; &amp; notes');
});

test('leaves plain-text pastes untouched in trix-before-paste', () => {
  const guard = loadGuard();
  const paste = {
    type: 'text/plain',
    string: 'Plain text <img src="x">',
  };

  guard.dispatch('trix-before-paste', { paste });
  assert.equal(paste.string, 'Plain text <img src="x">');
});

test('prevents dropped or pasted files on trix-file-accept', () => {
  const guard = loadGuard();
  let prevented = false;
  guard.dispatch('trix-file-accept', {
    preventDefault() {
      prevented = true;
    },
  });
  assert.equal(prevented, true);
});

test('preserves untouched legacy HTML across initialization and initial trix-change', () => {
  const guard = loadGuard();
  const legacyHtml = '<h2>Background</h2><p>Text<sup>2</sup></p><hr>';
  const trixNormalized = '<h1>Background</h1><div>Text2</div>';
  const input = { value: legacyHtml, defaultValue: legacyHtml };
  const { target } = makeEditor([]);
  target.inputElement = input;

  guard.dispatch('trix-before-initialize', { target });
  input.value = trixNormalized;
  guard.dispatch('trix-initialize', { target });
  assert.equal(input.value, legacyHtml);

  // Trix may fire an initial trix-change carrying its normalized HTML.
  input.value = trixNormalized;
  guard.dispatch('trix-change', { target });
  assert.equal(input.value, legacyHtml);
});

test('submits Trix HTML once the editor is edited and restores legacy HTML if undone', () => {
  const guard = loadGuard();
  const legacyHtml = '<h2>Background</h2><p>Text<sup>2</sup></p><hr>';
  const trixNormalized = '<h1>Background</h1><div>Text2</div>';
  const trixEdited = '<h1>Background</h1><div>Text2 updated</div>';
  const input = { value: legacyHtml, defaultValue: legacyHtml };
  const { target } = makeEditor([]);
  target.inputElement = input;

  guard.dispatch('trix-before-initialize', { target });
  input.value = trixNormalized;
  guard.dispatch('trix-initialize', { target });
  assert.equal(input.value, legacyHtml);

  input.value = trixEdited;
  guard.dispatch('trix-change', { target });
  assert.equal(input.value, trixEdited);

  input.value = trixNormalized;
  guard.dispatch('trix-change', { target });
  assert.equal(input.value, legacyHtml);
});

test('falls back to defaultValue when trix-before-initialize was not observed', () => {
  const guard = loadGuard();
  const legacyHtml = '<h2>Summary</h2><p>Note<sup>1</sup></p><hr>';
  const trixNormalized = '<h1>Summary</h1><div>Note1</div>';
  const input = makeHiddenInput(legacyHtml);
  const { target } = makeEditor([]);
  target.inputElement = input;
  target.defaultValue = legacyHtml;
  input.value = trixNormalized;

  guard.dispatch('trix-initialize', { target });
  assert.equal(input.value, legacyHtml);
});

// A real type=hidden input shares one value between value and defaultValue.
function makeHiddenInput(html) {
  let current = html;
  return {
    get value() {
      return current;
    },
    set value(next) {
      current = String(next);
    },
    get defaultValue() {
      return current;
    },
    set defaultValue(next) {
      current = String(next);
    },
  };
}

// Plays the start of a real editor: trix-before-initialize, Trix writing its own
// markup, then the microtask. trix-initialize has not fired yet.
function startEditor(guard, target, storedHtml, trixHtml) {
  const input = makeHiddenInput(storedHtml);
  target.inputElement = input;
  guard.dispatch('trix-before-initialize', { target });
  target.defaultValue = input.value;
  input.value = trixHtml;
  guard.runMicrotasks();
  return input;
}

test('keeps an edit made before trix-initialize', () => {
  const guard = loadGuard();
  const { target } = makeEditor([]);
  const input = startEditor(guard, target, '<p>Stored</p>', '<div>Stored</div>');

  input.value = '<div>Stored and pasted early</div>';
  guard.dispatch('trix-change', { target });
  guard.dispatch('trix-initialize', { target });

  assert.equal(input.value, '<div>Stored and pasted early</div>');
});

test('lets undo restore an image removed before trix-initialize', () => {
  const guard = loadGuard();
  const { target, attachments } = makeEditor(['https://example.com/a.jpg']);
  startEditor(guard, target, '<img src="a">', '<figure></figure>');

  attachments.splice(0, 1);
  guard.dispatch('trix-initialize', { target });
  const restored = makeAttachment('https://example.com/a.jpg', attachments);
  attachments.push(restored);
  guard.dispatch('trix-attachment-add', { target, attachment: restored });

  assert.equal(restored.removed, false);
});

const unsized = '<figure data-trix-attachment="{&quot;url&quot;:&quot;/a.jpg&quot;}">' +
  '<img src="/a.jpg"></figure>';
const sized = '<figure data-trix-attachment="{&quot;height&quot;:20,&quot;url&quot;:&quot;/a.jpg' +
  '&quot;,&quot;width&quot;:30}"><img src="/a.jpg" width="30" height="20"></figure>';

test('ignores image sizes Trix adds after loading a stored image', () => {
  const guard = loadGuard();
  const { target } = makeEditor([]);
  const stored = '<p><img src="/a.jpg"></p>';
  const input = startEditor(guard, target, stored, unsized);

  input.value = sized;
  guard.dispatch('trix-change', { target });

  assert.equal(input.value, stored);
});

test('keeps a text change made in a field whose images gained sizes', () => {
  const guard = loadGuard();
  const { target } = makeEditor([]);
  const input = startEditor(guard, target, '<p><img src="/a.jpg"></p>', unsized);

  input.value = `${sized}<div>width="30" is now typed text</div>`;
  guard.dispatch('trix-change', { target });

  assert.equal(input.value, `${sized}<div>width="30" is now typed text</div>`);
});
