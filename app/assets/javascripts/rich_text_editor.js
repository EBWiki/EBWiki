// The case form's Trix editors save plain HTML with no file storage behind
// them, so they refuse dropped or pasted files.
document.addEventListener('trix-file-accept', function (event) {
  event.preventDefault();
});
