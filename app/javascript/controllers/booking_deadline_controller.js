import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static values = { delay: Number, retry: Boolean }

  connect() {
    this.delayValueChanged()
  }

  disconnect() {
    window.clearTimeout(this.timeout)
  }

  retryValueChanged() {
    if (this.hasDelayValue) this.delayValueChanged()
  }

  delayValueChanged() {
    window.clearTimeout(this.timeout)
    this.timeout = window.setTimeout(
      () => {
        Turbo.session.refresh(document.baseURI)
        if (this.retryValue) this.delayValueChanged()
      },
      Math.min(this.delayValue, 2_147_483_647)
    )
  }
}
