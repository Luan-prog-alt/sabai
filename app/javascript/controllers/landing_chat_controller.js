import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["history"]

  connect() {
    this.observer = new MutationObserver(() => this.showLatestMessage())
    this.observer.observe(this.historyTarget, { childList: true })
    this.showLatestMessage()
  }

  disconnect() {
    this.observer.disconnect()
  }

  start() {
    this.element.dataset.chatStarted = ""
  }

  showLatestMessage() {
    if (!this.historyTarget.lastElementChild) return

    this.start()
    this.historyTarget.scrollTop = this.historyTarget.scrollHeight
  }
}
