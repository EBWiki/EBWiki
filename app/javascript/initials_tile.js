// A photo that fails to load is hidden, so the initials under it show with no broken image mark.
// The error event does not bubble, so this listens on the way down.
// Case page portraits swap to the no-photo frame the same way.
function hideInitialsPhoto(image) {
  image.style.visibility = "hidden";
}

function showCasePortraitFallback(image) {
  const stack = image.closest(".ebwiki-case__portrait-stack");
  if (stack) stack.classList.add("ebwiki-case__portrait-stack--fallback");
}

function portraitFailed(image) {
  if (image.classList.contains("ebwiki-case__portrait-photo")) {
    showCasePortraitFallback(image);
    return;
  }
  hideInitialsPhoto(image);
}

document.addEventListener("error", function (event) {
  if (!event.target.classList) return;
  if (event.target.classList.contains("ebwiki-initials-tile__photo") ||
      event.target.classList.contains("ebwiki-case__portrait-photo")) {
    portraitFailed(event.target);
  }
}, true);

// Import map modules run after the page is parsed, so a photo may have failed already.
document.querySelectorAll(".ebwiki-initials-tile__photo, .ebwiki-case__portrait-photo").forEach(function (image) {
  if (image.complete && image.naturalWidth === 0) {
    portraitFailed(image);
  }
});