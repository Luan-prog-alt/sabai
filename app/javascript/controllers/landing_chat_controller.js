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
    if (this.scrollFrame != null) cancelAnimationFrame(this.scrollFrame)
  }

  start() {
    this.element.dataset.chatStarted = ""
  }

  showLatestMessage() {
    if (!this.historyTarget.lastElementChild) return

    this.start()

    if (window.matchMedia("(min-width: 1081px)").matches) {
      // The stream can replace the composer or show the invitation after appending the reply.
      if (this.scrollFrame != null) cancelAnimationFrame(this.scrollFrame)
      this.scrollFrame = requestAnimationFrame(() => {
        this.scrollFrame = null
        this.historyTarget.scrollTop = this.historyTarget.scrollHeight
      })
      return
    }

    this.historyTarget.scrollTop = this.historyTarget.scrollHeight
  }
}
