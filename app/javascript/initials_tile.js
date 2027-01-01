// A photo that fails to load is hidden, so the initials under it show with no broken image mark.
// The error event does not bubble, so this listens on the way down.
function hideInitialsPhoto(image) {
  image.style.visibility = "hidden";
}

document.addEventListener("error", function (event) {
  if (event.target.classList && event.target.classList.contains("ebwiki-initials-tile__photo")) {
    hideInitialsPhoto(event.target);
  }
}, true);

// Import map modules run after the page is parsed, so a photo may have failed already.
document.querySelectorAll(".ebwiki-initials-tile__photo").forEach(function (image) {
  if (image.complete && image.naturalWidth === 0) {
    hideInitialsPhoto(image);
  }
});
