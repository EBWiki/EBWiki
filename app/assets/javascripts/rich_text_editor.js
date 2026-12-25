// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files and any new image or other
// attachment added while editing. Pasted HTML strips image and attachment
// elements before insertion so Trix never records a second undo entry that
// traps Undo. Each editor may still hold as many copies of an attachment as
// it loaded with, so undo can bring a stored image back.
//
// Trix also rewrites its hidden input during initialization, which would strip
// legacy HTML tags (such as h2, sup, or hr) from untouched fields on submit.
// Capture each field's stored HTML before Trix initializes and keep submitting
// that original HTML until the editor's serialized content actually changes.
// Image width and height do not count as a change: Trix adds them by itself
// once a stored image has loaded.
(function () {
  var storedCounts = new WeakMap();
  var pendingOriginals = new WeakMap();
  var preservedFields = new WeakMap();

  function inputFor(editorElement) {
    if (!editorElement) return null;
    if (editorElement.inputElement) return editorElement.inputElement;
    if (typeof editorElement.getAttribute === 'function') {
      var inputId = editorElement.getAttribute('input');
      if (inputId && typeof document.getElementById === 'function') {
        return document.getElementById(inputId);
      }
    }
    return null;
  }

  function countsIn(editor) {
    var counts = new Map();
    editor.getDocument().getAttachments().forEach(function (attachment) {
      var url = attachment.getURL();
      if (url) {
        counts.set(url, (counts.get(url) || 0) + 1);
      }
    });
    return counts;
  }

  function stripPastedAttachments(html) {
    var template = document.createElement('template');
    template.innerHTML = html;
    var nodes = template.content.querySelectorAll('img, [data-trix-attachment]');
    for (var i = 0; i < nodes.length; i += 1) {
      nodes[i].remove();
    }
    return {
      html: template.innerHTML,
      removed: nodes.length > 0,
      text: template.content.textContent,
    };
  }

  // Both patterns match only inside tags: Trix escapes "<" and keeps plain
  // quotes in text, so neither can match words a person typed.
  function withoutImageSizes(html) {
    return html
      .replace(/<img\b[^>]*>/gi, function (tag) {
        return tag.replace(/\s(?:width|height)="[^"]*"/gi, '');
      })
      .replace(/\sdata-trix-attachment="[^"]*"/gi, function (attribute) {
        return attribute
          .replace(/,&quot;(?:width|height)&quot;:\d+/g, '')
          .replace(/&quot;(?:width|height)&quot;:\d+,?/g, '');
      });
  }

  // Records where one field started. Runs once per editor, after Trix has
  // loaded the stored HTML.
  function remember(editorElement) {
    if (storedCounts.has(editorElement) || !editorElement.editor) return;
    storedCounts.set(editorElement, countsIn(editorElement.editor));

    var input = inputFor(editorElement);
    if (!input) return;

    // A hidden input's defaultValue follows its value, so it cannot supply the
    // stored HTML. The editor keeps its own copy from before it loaded.
    var originalValue = input.value;
    if (pendingOriginals.has(editorElement)) {
      originalValue = pendingOriginals.get(editorElement);
    } else if (typeof editorElement.defaultValue === 'string') {
      originalValue = editorElement.defaultValue;
    }
    pendingOriginals.delete(editorElement);

    preservedFields.set(editorElement, {
      input: input,
      originalValue: originalValue,
      trixInitialValue: withoutImageSizes(input.value),
    });
    input.value = originalValue;
  }

  // Trix builds the editor right after this event, in the same run of code, and
  // only sends trix-initialize a frame later, when people can already type or
  // paste. A microtask runs between the two.
  document.addEventListener('trix-before-initialize', function (event) {
    var editorElement = event.target;
    var input = inputFor(editorElement);
    if (input) {
      pendingOriginals.set(editorElement, input.value);
    }
    queueMicrotask(function () {
      remember(editorElement);
    });
  });

  // Text a person can read. Spaces, characters that show nothing (such as a zero-width
  // space) and Trix's attachment placeholder do not count.
  function hasReadableText(text) {
    return String(text || '').replace(/[\s\p{Cf}\uFFFC]/gu, '') !== '';
  }

  function escapeText(text) {
    return text
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/\r?\n/g, '<br>');
  }

  // Trix replaces the selection with whatever a paste leaves behind. The editor refuses
  // images and files, so stop a paste that would leave nothing and the selected text stays.
  // The clipboard's HTML is not parsed here: its plain text tells whether there is
  // anything to read, and is inserted directly when Trix would take the file instead.
  function cancelAttachmentOnlyPaste(event) {
    var data = event.clipboardData || event.dataTransfer;
    var target = event.target;
    var editorElement = data && target && target.closest && target.closest('trix-editor');
    if (!editorElement) return;
    // Trix turns a pasted URL into a link, so that paste does insert something.
    if (data.getData('URL')) return;

    var html = data.getData('text/html');
    var hasFiles = Boolean(data.files && data.files.length);
    if (!hasFiles && !/<img\b|data-trix-attachment/i.test(html)) return;

    // Beside a file, Trix inserts the text only when there is no HTML or the HTML comes
    // from Microsoft Office. Otherwise it takes the file, which the editor refuses.
    var insertsText = !hasFiles || !html ||
      html.indexOf('urn:schemas-microsoft-com:office:office') !== -1;
    var plain = data.getData('text/plain');
    var readable = hasReadableText(plain);
    if (insertsText && readable) return;

    event.preventDefault();
    event.stopImmediatePropagation();

    if (readable && editorElement.editor) {
      editorElement.editor.recordUndoEntry('Paste');
      editorElement.editor.insertString(plain.replace(/\r\n?/g, '\n'));
    }
  }

  // Capture phase, so this runs before Trix's own handlers on the editor.
  document.addEventListener('paste', cancelAttachmentOnlyPaste, true);
  document.addEventListener('beforeinput', function (event) {
    if (event.inputType === 'insertFromPaste') cancelAttachmentOnlyPaste(event);
  }, true);

  document.addEventListener('trix-initialize', function (event) {
    remember(event.target);
  });

  document.addEventListener('trix-change', function (event) {
    var state = preservedFields.get(event.target);
    if (!state) return;

    if (withoutImageSizes(state.input.value) === state.trixInitialValue) {
      state.input.value = state.originalValue;
    }
  });

  document.addEventListener('trix-file-accept', function (event) {
    event.preventDefault();
  });

  document.addEventListener('trix-before-paste', function (event) {
    var paste = event.paste;
    if (!paste || paste.type !== 'text/html' || typeof paste.html !== 'string') return;

    var stripped = stripPastedAttachments(paste.html);
    paste.html = stripped.html;

    // Stripping can take the words with it, such as a file name inside an attachment.
    // Insert the clipboard's plain text then, so the selection is not replaced by nothing.
    if (!stripped.removed || hasReadableText(stripped.text)) return;
    var data = paste.dataTransfer || paste.clipboard;
    var plain = data ? data.getData('text/plain') : '';
    if (hasReadableText(plain)) paste.html = escapeText(plain);
  });

  document.addEventListener('trix-attachment-add', function (event) {
    var url = event.attachment.getURL();
    var stored = storedCounts.get(event.target);
    var allowed = stored ? (stored.get(url) || 0) : 0;
    var present = countsIn(event.target.editor).get(url) || 0;

    if (!url || present > allowed) {
      event.attachment.remove();
    }
  });
})();
