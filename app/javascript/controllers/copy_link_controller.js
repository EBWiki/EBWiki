import { Controller } from "@hotwired/stimulus"

const DEFAULT_LABEL = "Copy link"
const COPIED_LABEL = "Link copied"
const LABEL_RESET_MS = 2000

// Copies the case page URL for the share row. Announces success in an aria-live region and
// briefly updates the visible button label.
export default class extends Controller {
  static targets = ["status", "label"]
  static values = { url: String }

  connect() {
    this.resetTimer = null
  }

  disconnect() {
    if (this.resetTimer) clearTimeout(this.resetTimer)
  }

  async copy() {
    const url = this.urlValue
    if (!url) return

    try {
      await navigator.clipboard.writeText(url)
      this.confirmCopy(true)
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
    this.confirmCopy(copied)
  }

  confirmCopy(copied) {
    const message = copied ? COPIED_LABEL : "Could not copy link"
    if (copied) {
      this.showCopiedLabel()
    }
    this.announce(message)
  }

  showCopiedLabel() {
    if (this.hasLabelTarget) {
      this.labelTarget.textContent = COPIED_LABEL
    }
    if (this.resetTimer) clearTimeout(this.resetTimer)
    this.resetTimer = window.setTimeout(() => {
      if (this.hasLabelTarget) {
        this.labelTarget.textContent = DEFAULT_LABEL
      }
    }, LABEL_RESET_MS)
  }

  announce(message) {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = message
    }
  }
}