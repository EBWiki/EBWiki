// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files and any new image or other
// attachment added while editing. Each editor may hold as many copies of an
// attachment as it loaded with, so undo can bring a stored image back but a
// paste cannot add another copy of it.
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

  document.addEventListener('trix-initialize', function (event) {
    storedCounts.set(event.target, countsIn(event.target.editor));
  });

  document.addEventListener('trix-file-accept', function (event) {
    event.preventDefault();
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
