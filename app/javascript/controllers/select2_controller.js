import { Controller } from "@hotwired/stimulus"

// Turns a <select> into a select2 search box.
//
// This replaces the inline `$('#case_agency_ids').select2()` call in the case
// form and the page-wide `$(".select2").select2()` call in select.js. With
// jQuery loaded as a deferred module, the inline call ran before `$` existed.
export default class extends Controller {
  connect() {
    window.jQuery(this.element).select2()
  }

  disconnect() {
    const element = window.jQuery(this.element)
    if (element.hasClass("select2-hidden-accessible")) element.select2("destroy")
  }
}
