import { Controller } from "@hotwired/stimulus"

const EXIT_DURATION_MS = 200

export default class extends Controller {
  static values = { timeout: { type: Number, default: 0 } }

  connect() {
    this.dismissing = false
    this.remaining = this.timeoutValue
    this.clearTimers()
    this.schedule()
  }

  disconnect() {
    this.clearTimers()
  }

  beforeCache() {
    this.clearTimers()
    this.element.remove()
  }

  pause() {
    if (this.dismissing || !this.timer || !this.startedAt) return

    this.remaining = Math.max(0, this.remaining - (Date.now() - this.startedAt))
    this.clearDismissTimer()
  }

  resume() {
    if (this.dismissing || this.timeoutValue <= 0 || this.timer) return

    if (this.remaining <= 0) {
      this.dismiss()
    } else {
      this.schedule()
    }
  }

  dismiss() {
    if (this.dismissing) return

    this.dismissing = true
    this.clearTimers()

    if (this.prefersReducedMotion()) {
      this.element.remove()
      return
    }

    this.element.classList.add("is-leaving")
    const finalize = () => {
      this.clearExitTimer()
      this.element.remove()
    }
    this.element.addEventListener("transitionend", finalize, { once: true })
    this.exitTimer = setTimeout(finalize, EXIT_DURATION_MS)
  }

  schedule() {
    this.clearDismissTimer()
    if (this.remaining <= 0) return

    this.startedAt = Date.now()
    this.timer = setTimeout(() => this.dismiss(), this.remaining)
  }

  clearDismissTimer() {
    if (this.timer) {
      clearTimeout(this.timer)
      this.timer = null
    }
    this.startedAt = null
  }

  clearExitTimer() {
    if (this.exitTimer) {
      clearTimeout(this.exitTimer)
      this.exitTimer = null
    }
  }

  clearTimers() {
    this.clearDismissTimer()
    this.clearExitTimer()
  }

  prefersReducedMotion() {
    return typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }
}
