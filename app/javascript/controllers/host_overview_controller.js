import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["summary", "cleanings"]

  connect() {
    this.showSection()
  }

  showSection() {
    const showCleanings = window.location.hash === "#cleanings"
    const changed = this.element.dataset.cleanings !== String(showCleanings)

    this.element.dataset.cleanings = showCleanings
    this.summaryTarget.hidden = showCleanings
    this.cleaningsTarget.hidden = !showCleanings

    if (showCleanings && changed) this.cleaningsTarget.scrollIntoView()
  }
}
