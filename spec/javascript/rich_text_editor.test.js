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
  vm.runInNewContext(scriptSource, { document: fakeDocument, WeakMap, Map });
  return {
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
  const input = { value: trixNormalized, defaultValue: legacyHtml };
  const { target } = makeEditor([]);
  target.inputElement = input;

  guard.dispatch('trix-initialize', { target });
  assert.equal(input.value, legacyHtml);
});
