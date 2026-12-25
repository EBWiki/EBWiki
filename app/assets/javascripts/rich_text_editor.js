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
    return template.innerHTML;
  }

  document.addEventListener('trix-before-initialize', function (event) {
    var input = inputFor(event.target);
    if (input) {
      pendingOriginals.set(event.target, input.value);
    }
  });

  document.addEventListener('trix-initialize', function (event) {
    storedCounts.set(event.target, countsIn(event.target.editor));
    var input = inputFor(event.target);
    if (!input) return;

    var originalValue = pendingOriginals.has(event.target)
      ? pendingOriginals.get(event.target)
      : (typeof input.defaultValue === 'string' ? input.defaultValue : input.value);
    pendingOriginals.delete(event.target);

    preservedFields.set(event.target, {
      input: input,
      originalValue: originalValue,
      trixInitialValue: input.value,
    });
    input.value = originalValue;
  });

  document.addEventListener('trix-change', function (event) {
    var state = preservedFields.get(event.target);
    if (!state) return;

    if (state.input.value === state.trixInitialValue) {
      state.input.value = state.originalValue;
    }
  });

  document.addEventListener('trix-file-accept', function (event) {
    event.preventDefault();
  });

  document.addEventListener('trix-before-paste', function (event) {
    if (event.paste && event.paste.type === 'text/html' && typeof event.paste.html === 'string') {
      event.paste.html = stripPastedAttachments(event.paste.html);
    }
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
