// The case form's Trix editors save plain HTML with no file storage behind
<<<<<<< HEAD
// them, so they refuse dropped or pasted files and any image or other
// attachment added while editing. Attachments already in a field when the
// page loads are kept.
document.addEventListener('trix-file-accept', function (event) {
  event.preventDefault();
});

document.addEventListener('trix-attachment-add', function (event) {
  event.attachment.remove();
});
=======
// them, so they refuse dropped or pasted files and keep untouched fields on
// their stored markup instead of Trix's serialized copy.
(function () {
  function inputForEditor(editor) {
    return document.getElementById(editor.getAttribute('input'));
  }

  document.addEventListener('trix-file-accept', function (event) {
    event.preventDefault();
  });

  document.addEventListener('trix-attachment-add', function (event) {
    event.preventDefault();
  });

  document.addEventListener('trix-initialize', function (event) {
    var input = inputForEditor(event.target);
    if (!input || input.dataset.originalHtml === undefined) {
      return;
    }

    requestAnimationFrame(function () {
      input.dataset.richTextInitialized = 'true';
    });
  });

  document.addEventListener('trix-change', function (event) {
    var input = inputForEditor(event.target);
    if (input && input.dataset.richTextInitialized === 'true') {
      input.dataset.richTextDirty = 'true';
    }
  });

  document.addEventListener('submit', function (event) {
    var form = event.target;
    if (!form.querySelector || !form.querySelector('trix-editor')) {
      return;
    }

    form.querySelectorAll('input[data-original-html]').forEach(function (input) {
      if (input.dataset.richTextDirty !== 'true') {
        input.value = input.dataset.originalHtml;
      }
    });
  }, true);
})();
>>>>>>> 96ffb695 (Preserve legacy case HTML when saving Trix fields)
