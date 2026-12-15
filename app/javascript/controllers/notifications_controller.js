import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toggle", "panel"]

  connect() {
    this.close()
  }

  toggle() {
    const opening = this.panelTarget.hidden
    this.panelTarget.hidden = !opening
    this.toggleTarget.setAttribute("aria-expanded", String(opening))
  }

  closeOutside(event) {
    if (this.panelTarget.hidden) return
    if (this.element.contains(event.target)) return

    this.close()
  }

  closeOnEscape() {
    if (this.panelTarget.hidden) return

    this.close()
    this.toggleTarget.focus()
  }

  close() {
    if (!this.hasPanelTarget || !this.hasToggleTarget) return

    this.panelTarget.hidden = true
    this.toggleTarget.setAttribute("aria-expanded", "false")
  }
}
