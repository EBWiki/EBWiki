// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files and any new image or other
// attachment added while editing. Pasted HTML strips image and attachment
// elements before insertion so Trix never records a second undo entry that
// traps Undo. Each editor may still hold as many copies of an attachment as
// it loaded with, so undo can bring a stored image back.
(function () {
  var storedCounts = new WeakMap();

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

  document.addEventListener('trix-initialize', function (event) {
    storedCounts.set(event.target, countsIn(event.target.editor));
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
