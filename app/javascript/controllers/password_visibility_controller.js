import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "button", "icon"]

  connect() {
    this.buttonTarget.hidden = false
  }

  toggle() {
    this.setVisibility(this.inputTarget.type === "password")
  }

  hide() {
    this.setVisibility(false)
  }

  setVisibility(visible) {
    this.inputTarget.type = visible ? "text" : "password"
    this.buttonTarget.setAttribute("aria-pressed", String(visible))
    this.iconTarget.classList.toggle("fa-eye", !visible)
    this.iconTarget.classList.toggle("fa-eye-slash", visible)
  }
}
