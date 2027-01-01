// The narrow-screen menu collapses only under this class, so the links stay on the page until this
// script can open them again. The click handler is on document because the header is not parsed yet.
document.addEventListener("click", function (event) {
  var toggle = event.target.closest("[data-ebwiki-nav-toggle]");
  if (!toggle) {
    return;
  }

  var open = document.getElementById("ebwiki-site-header").classList.toggle("is-nav-open");
  toggle.setAttribute("aria-expanded", open ? "true" : "false");
});
document.documentElement.classList.add("has-ebwiki-nav");
