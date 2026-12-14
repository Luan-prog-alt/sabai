import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["launcher", "panel", "title", "composer"]

  toggle() {
    if (this.panelTarget.hidden) {
      this.panelTarget.hidden = false
      this.launcherTarget.setAttribute("aria-expanded", "true")
      this.titleTarget.focus()
    } else {
      this.minimize()
    }
  }

  minimize() {
    this.panelTarget.hidden = true
    this.launcherTarget.setAttribute("aria-expanded", "false")
    this.launcherTarget.focus()
  }

  close() {
    this.questionField.value = ""
    this.minimize()
  }

  suggest(event) {
    this.questionField.value = event.currentTarget.textContent.trim()
    this.questionField.focus()
  }

  get questionField() {
    return this.composerTarget.querySelector("textarea")
  }
}
