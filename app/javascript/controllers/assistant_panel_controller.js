import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["launcher", "panel", "title", "composer", "body", "history", "notice", "loading"]

  connect() {
    this.observer = new MutationObserver(() => this.scrollToBottom())
    this.observer.observe(this.historyTarget, { childList: true })
  }

  disconnect() {
    this.observer.disconnect()
    if (!this.element.isConnected) this.submission?.stop()
  }

  toggle() {
    if (this.panelTarget.hidden) {
      this.panelTarget.hidden = false
      this.launcherTarget.setAttribute("aria-expanded", "true")
      this.titleTarget.focus({ preventScroll: true })
      this.scrollToBottom()
    } else {
      this.minimize()
    }
  }

  scrollToBottom() {
    requestAnimationFrame(() => {
      if (!this.element.isConnected || this.panelTarget.hidden) return

      this.bodyTarget.scrollTop = this.bodyTarget.scrollHeight
    })
  }

  minimize() {
    this.panelTarget.hidden = true
    this.launcherTarget.setAttribute("aria-expanded", "false")
    this.launcherTarget.focus({ preventScroll: true })
  }

  close() {
    this.questionField.value = ""
    this.minimize()
  }

  suggest(event) {
    if (this.submission) return

    this.questionField.value = event.currentTarget.textContent.trim()
    this.questionField.focus()
  }

  guard(event) {
    if (this.submission) event.preventDefault()
  }

  start({ detail: { formSubmission } }) {
    this.submission = formSubmission
    this.noticeTarget.replaceChildren()
    this.setBusy(true)
  }

  finish({ detail: { formSubmission, success, fetchResponse } }) {
    if (this.submission !== formSubmission) return

    this.submission = null
    this.setBusy(false)
    if (success) {
      this.questionField.value = ""
    } else if (!fetchResponse?.contentType?.includes("text/vnd.turbo-stream.html")) {
      const notice = document.createElement("p")
      notice.setAttribute("role", "alert")
      notice.className = "text-danger"
      notice.textContent = "Ask Sabai could not answer. Check your connection and try again."
      this.noticeTarget.replaceChildren(notice)
    }
  }

  resetIfIdentityChanges({ detail: { newBody } }) {
    if (!newBody.querySelector(`#${this.element.id}`)) this.reset()
  }

  reset() {
    const submission = this.submission
    this.submission = null
    submission?.stop()
    this.historyTarget.replaceChildren()
    this.noticeTarget.replaceChildren()
    this.questionField.value = ""
    this.setBusy(false)
    this.panelTarget.hidden = true
    this.launcherTarget.setAttribute("aria-expanded", "false")
    this.dispatch("reset")
  }

  setBusy(busy) {
    this.loadingTarget.hidden = !busy
    this.composerTarget.querySelector("input[type=submit]").disabled = busy
    this.questionField.readOnly = busy
  }

  get questionField() {
    return this.composerTarget.querySelector("textarea")
  }
}
