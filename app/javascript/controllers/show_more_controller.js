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
    const link = event.target.closest("[data-show-more-toggle]")
    if (!link || !this.element.contains(link)) return

    event.preventDefault()
    const kind = link.dataset.showMoreToggle

    if (kind === "more") {
      link.remove()
      this.itemTargets.forEach((item) => { item.hidden = false })
      this.element.appendChild(this.createToggleRow("less", "Show less"))
    } else {
      link.remove()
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

  createToggleRow(kind, label) {
    const li = document.createElement("li")
    li.className = `${kind} btn btn-xs btn-default`
    li.dataset.showMoreToggle = kind

    const anchor = document.createElement("a")
    anchor.href = ""
    anchor.textContent = label
    li.appendChild(anchor)

    return li
  }
}
