import { Controller } from "@hotwired/stimulus"

// Turns a <select> into a select2 search box.
//
// This replaces the inline `$('#case_agency_ids').select2()` call in the case
// form and the page-wide `$(".select2").select2()` call in select.js. With
// jQuery loaded as a deferred module, the inline call ran before `$` existed.
export default class extends Controller {
  connect() {
    window.jQuery(this.element).select2()
    if (this.element.multiple) this.nameFromLabel()
  }

  disconnect() {
    const element = window.jQuery(this.element)
    element.off("select2:open.ebwikiName")
    if (element.hasClass("select2-hidden-accessible")) element.select2("destroy")
  }

  // Select2 draws a list and a search box of its own; name both after the field's label.
  nameFromLabel() {
    const $ = window.jQuery
    const id = this.element.id
    const label = $('label[for="' + id + '"]')[0]
    if (!label) return

    label.id = label.id || id + "_label"
    $(this.element).next(".select2-container")
      .find(".select2-selection, .select2-search__field")
      .attr("aria-labelledby", label.id)
    // The list of choices is drawn only when it opens.
    $(this.element).on("select2:open.ebwikiName", () => {
      $("#select2-" + id + "-results").attr("aria-labelledby", label.id)
    })
  }
}
