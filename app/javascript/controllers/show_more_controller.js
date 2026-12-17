import { Controller } from "@hotwired/stimulus"

// Collapses a long list to its first `threshold` items (default 10) and adds a
// "Show more" / "Show less" toggle row. Lists with `threshold` items or fewer
// are left alone. The old jQuery used `li:gt(10)`, which kept 11 links visible
// and showed a toggle that revealed nothing for a list of exactly 11 links;
// this controller shows exactly `threshold` links instead.
export default class extends Controller {
  static targets = ["item"]
  static values = { threshold: { type: Number, default: 10 } }

  connect() {
    this.removeToggleRows()
    if (this.itemTargets.length <= this.thresholdValue) return

    this.hideBeyondThreshold()
    this.element.appendChild(this.createToggleRow("more", "Show more"))
  }

  handleToggle(event) {
    const row = event.target.closest("[data-show-more-toggle]")
    if (!row || !this.element.contains(row)) return

    event.preventDefault()
    const kind = row.dataset.showMoreToggle

    if (kind === "more") {
      row.remove()
      this.itemTargets.forEach((item) => { item.hidden = false })
      this.element.appendChild(this.createToggleRow("less", "Show less"))
    } else {
      row.remove()
      this.hideBeyondThreshold()
      this.element.appendChild(this.createToggleRow("more", "Show more"))
    }
  }

  disconnect() {
    this.removeToggleRows()
    this.itemTargets.forEach((item) => { item.hidden = false })
  }

  removeToggleRows() {
    this.element.querySelectorAll(":scope > [data-show-more-toggle]").forEach((row) => row.remove())
  }

  hideBeyondThreshold() {
    this.itemTargets.forEach((item, index) => {
      item.hidden = index >= this.thresholdValue
    })
  }

  // The toggle is a button, not a link: vendor/javascript/select.js binds a
  // click handler to every <a> on iPhone and iPad that stops the click before
  // it reaches handleToggle.
  createToggleRow(kind, label) {
    const li = document.createElement("li")
    li.dataset.showMoreToggle = kind

    const button = document.createElement("button")
    button.type = "button"
    button.className = "btn btn-xs btn-default"
    button.textContent = label
    li.appendChild(button)

    return li
  }
}
