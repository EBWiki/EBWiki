import { Controller } from "@hotwired/stimulus"

// Hover popover from Bootstrap 3. The title, content, placement and container
// come from the element's own data-title, data-content, data-placement and
// data-container attributes, so the view keeps all the copy.
//
// This replaces the inline `$('[data-toggle="popover"]').popover()` scripts in
// the case views. With jQuery loaded as a deferred module, those inline scripts
// ran before `$` existed.
export default class extends Controller {
  connect() {
    window.jQuery(this.element).popover({ trigger: "hover" })
  }

  disconnect() {
    window.jQuery(this.element).popover("destroy")
  }
}
