import { Controller } from "@hotwired/stimulus"

// Copies the case page URL for the share row. Announces success in an aria-live region.
export default class extends Controller {
  static targets = ["status"]
  static values = { url: String }

  async copy() {
    const url = this.urlValue
    if (!url) return

    try {
      await navigator.clipboard.writeText(url)
      this.announce("Link copied")
    } catch (_error) {
      this.fallbackCopy(url)
    }
  }

  fallbackCopy(url) {
    const field = document.createElement("textarea")
    field.value = url
    field.setAttribute("readonly", "")
    field.className = "visually-hidden"
    this.element.appendChild(field)
    field.select()
    const copied = document.execCommand("copy")
    field.remove()
    this.announce(copied ? "Link copied" : "Could not copy link")
  }

  announce(message) {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = message
    }
  }
}