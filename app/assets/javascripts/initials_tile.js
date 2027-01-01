// A photo that fails to load is hidden, so the initials under it show with no broken image mark.
// The error event does not bubble, so this listens on the way down. The script is in the head,
// so it is listening before any photo loads.
document.addEventListener("error", function (event) {
  if (event.target.classList && event.target.classList.contains("ebwiki-initials-tile__photo")) {
    event.target.style.visibility = "hidden";
  }
}, true);
