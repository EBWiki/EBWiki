// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files and any image or other
// attachment added while editing. Attachments already in a field when the
// page loads are kept.
document.addEventListener('trix-file-accept', function (event) {
  event.preventDefault();
});

document.addEventListener('trix-attachment-add', function (event) {
  if (event.attachment.file) {
    event.attachment.remove();
  }
});
