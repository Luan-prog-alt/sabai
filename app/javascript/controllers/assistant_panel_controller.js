import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { transportError: String }
  static targets = ["launcher", "panel", "title", "composer", "body", "history", "notice", "loading",
    "briefing", "badge", "briefingLabel", "conversationToken"]

  connect() {
    this.observer = new MutationObserver(() => this.scrollToBottom())
    this.observer.observe(this.historyTarget, { childList: true })
    this.refreshBriefing()
    this.viewport = window.visualViewport
    this.fitViewport = this.fitViewport.bind(this)
    this.viewport?.addEventListener("resize", this.fitViewport)
    this.viewport?.addEventListener("scroll", this.fitViewport)
  }

  disconnect() {
    this.observer.disconnect()
    this.viewport?.removeEventListener("resize", this.fitViewport)
    this.viewport?.removeEventListener("scroll", this.fitViewport)
    if (!this.element.isConnected) this.submission?.stop()
  }

  toggle() {
    if (this.panelTarget.hidden) {
      this.panelTarget.hidden = false
      this.launcherTarget.setAttribute("aria-expanded", "true")
      this.titleTarget.focus({ preventScroll: true })
      this.fitViewport()
      if (this.briefingMarkup) {
        this.bodyTarget.scrollTop = 0
      } else {
        this.scrollToBottom()
      }
    } else {
      this.minimize()
    }
  }

  refreshBriefing() {
    if (!this.hasBriefingTarget) return

    const snapshot = document.getElementById(`${this.element.id}-briefing`)
    const markup = snapshot?.innerHTML
    if (markup === this.briefingMarkup) return

    this.briefingMarkup = markup
    if (snapshot) {
      this.briefingTarget.replaceChildren(snapshot.content.cloneNode(true))
    } else {
      this.briefingTarget.replaceChildren()
    }
    const count = Number(snapshot?.dataset.count || 0)
    const issueKeys = new Set(snapshot?.dataset.issueKeys?.split(" ").filter(Boolean))
    const hasNewIssue = [...issueKeys].some((key) => !this.briefingIssueKeys?.has(key))
    this.briefingIssueKeys = issueKeys
    this.badgeTarget.dataset.severity = snapshot?.dataset.severity || ""
    if (hasNewIssue) this.badgeTarget.dataset.pulse = ""
    if (count === 0) this.stopBadgePulse()
    this.badgeTarget.textContent = count || ""
    this.badgeTarget.hidden = count === 0
    this.briefingLabelTarget.textContent = count ? snapshot.dataset.label : ""
    if (count) {
      this.launcherTarget.setAttribute("aria-describedby", this.briefingLabelTarget.id)
    } else {
      this.launcherTarget.removeAttribute("aria-describedby")
    }
  }

  stopBadgePulse() {
    delete this.badgeTarget.dataset.pulse
  }

  fitViewport() {
    if (!this.viewport) return

    let offset = 0
    let right = 0
    if (!this.panelTarget.hidden) {
      const bounds = this.element.getBoundingClientRect()
      const insets = window.getComputedStyle(this.element)
      // The fixed containing block can already be sized to the visual viewport.
      const fixedBottom = bounds.bottom + parseFloat(insets.bottom)
      const fixedRight = bounds.right + parseFloat(insets.right)
      offset = Math.max(0, fixedBottom - (this.viewport.offsetTop + this.viewport.height))
      right = Math.max(0, fixedRight - (this.viewport.offsetLeft + this.viewport.width))
    }
    this.element.toggleAttribute("data-keyboard-open", this.viewport.scale === 1 && offset > 0)
    this.element.style.setProperty("--assistant-keyboard-offset", `${offset}px`)
    this.element.style.setProperty("--assistant-visible-height", `${this.viewport.height}px`)
    this.element.style.setProperty("--assistant-viewport-right", `${right}px`)
    this.element.style.setProperty("--assistant-visible-width", `${this.viewport.width}px`)
  }

  scrollToBottom() {
    requestAnimationFrame(() => {
      if (!this.element.isConnected || this.panelTarget.hidden) return

      this.bodyTarget.scrollTop = this.bodyTarget.scrollHeight
    })
  }

  minimize() {
    this.panelTarget.hidden = true
    this.fitViewport()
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
    this.element.toggleAttribute("data-conversation-started", true)
    this.noticeTarget.replaceChildren()
    this.setBusy(true)
  }

  finish({ detail: { formSubmission, success, fetchResponse } }) {
    if (this.submission !== formSubmission) return

    this.submission = null
    this.setBusy(false)
    if (success) {
      this.questionField.value = ""
    } else if (!this.noticeTarget.firstElementChild && !fetchResponse?.contentType?.includes("text/vnd.turbo-stream.html")) {
      const notice = document.createElement("p")
      notice.setAttribute("role", "alert")
      notice.className = "text-danger"
      notice.textContent = this.transportErrorValue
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
    if (this.hasConversationTokenTarget) {
      const bytes = window.crypto.getRandomValues(new Uint8Array(12))
      this.conversationTokenTarget.value = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("")
    }
    this.element.toggleAttribute("data-conversation-started", false)
    this.noticeTarget.replaceChildren()
    if (this.hasBriefingTarget) {
      this.briefingMarkup = undefined
      this.briefingIssueKeys = undefined
      this.briefingTarget.replaceChildren()
      this.badgeTarget.textContent = ""
      this.badgeTarget.hidden = true
      this.stopBadgePulse()
      this.briefingLabelTarget.textContent = ""
      this.launcherTarget.removeAttribute("aria-describedby")
    }
    this.questionField.value = ""
    this.setBusy(false)
    this.panelTarget.hidden = true
    this.fitViewport()
    this.launcherTarget.setAttribute("aria-expanded", "false")
    this.dispatch("reset")
  }

  setBusy(busy) {
    this.loadingTarget.hidden = !busy
    this.composerTarget.querySelector("[data-chat-composer-target=submit]").disabled = busy
    this.questionField.readOnly = busy
  }

  get questionField() {
    return this.composerTarget.querySelector("textarea")
  }
}
