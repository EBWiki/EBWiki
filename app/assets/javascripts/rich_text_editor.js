// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files and any new image or other
// attachment added while editing. Attachments already in a field when the
// editor loads are kept, including when undo brings one back.
(function () {
  var storedUrls = new WeakMap();

  function urlsIn(editor) {
    return editor.getDocument().getAttachments().map(function (attachment) {
      return attachment.getURL();
    });
  }

  document.addEventListener('trix-initialize', function (event) {
    storedUrls.set(event.target, urlsIn(event.target.editor));
  });

  document.addEventListener('trix-file-accept', function (event) {
    event.preventDefault();
  });

  document.addEventListener('trix-attachment-add', function (event) {
    var allowed = storedUrls.get(event.target) || [];
    var url = event.attachment.getURL();

    if (!url || allowed.indexOf(url) === -1) {
      event.attachment.remove();
    }
  });
})();
