import { Controller } from "@hotwired/stimulus"

// Bootstrap 3 popover. The trigger, title, content, placement and container
// come from the element's own data-trigger, data-title, data-content,
// data-placement and data-container attributes, so the view keeps all of it.
//
// This replaces the inline `$('[data-toggle="popover"]').popover()` scripts in
// the case views. With jQuery loaded as a deferred module, those inline scripts
// ran before `$` existed.
export default class extends Controller {
  connect() {
    // Help marks are images, so they also open on keyboard focus.
    const options = this.element.tagName === "IMG" ? { trigger: "hover focus" } : {}
    window.jQuery(this.element).popover(options)
  }

  disconnect() {
    window.jQuery(this.element).popover("destroy")
  }
}
