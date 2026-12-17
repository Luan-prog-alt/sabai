import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { transportError: String }
  static targets = ["launcher", "panel", "title", "composer", "body", "history", "notice", "loading",
    "briefing", "badge", "briefingLabel", "conversationToken", "proactiveForm", "proactive", "unread"]

  connect() {
    this.observer = new MutationObserver((changes) => this.scrollAfterUpdate(changes))
    this.observer.observe(this.historyTarget, { childList: true })
    if (this.hasProactiveTarget) this.observer.observe(this.proactiveTarget, { childList: true })
    this.refreshBriefing()
    this.viewport = window.visualViewport
    this.fitViewport = this.fitViewport.bind(this)
    this.viewport?.addEventListener("resize", this.fitViewport)
    this.viewport?.addEventListener("scroll", this.fitViewport)
  }

  disconnect() {
    this.observer.disconnect()
    clearTimeout(this.timedReplacement)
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
      this.updateUnread()
      this.requestReplacement()
      if (this.briefingMarkup) {
        this.bodyTarget.scrollTop = 0
      } else {
        this.scrollToBottom()
      }
    } else {
      this.minimize()
    }
  }

  requestReplacement() {
    if (!this.hasProactiveFormTarget || !this.replacementKeys || this.submission) return
    if (this.requestedReplacementKeys === this.replacementKeys) return

    this.requestedReplacementKeys = this.replacementKeys
    this.submitReplacement()
  }

  submitReplacement(token = "") {
    const form = this.proactiveFormTarget
    form.elements["assistant[conversation_token]"].value = this.conversationTokenTarget.value
    const timed = form.elements["assistant[timed_cancellation]"]
    if (timed) timed.value = token
    form.requestSubmit()
  }

  scheduleTimedReplacement(snapshot) {
    const key = snapshot?.dataset.timedKey
    if (key === this.timedReplacementKey) return

    clearTimeout(this.timedReplacement)
    this.timedReplacementKey = key
    if (!key || !this.hasProactiveFormTarget) return

    this.timedReplacement = setTimeout(() => {
      const token = snapshot.dataset.timedToken || ""
      if (this.submission) this.queuedReplacement = token
      else this.submitReplacement(token)
    }, Number(snapshot.dataset.timedDelay))
  }

  refreshBriefing() {
    if (!this.hasBriefingTarget) return

    const snapshot = document.getElementById(`${this.element.id}-briefing`)
    this.scheduleTimedReplacement(snapshot)
    const markup = snapshot?.innerHTML
    this.replacementKeys = snapshot?.dataset.replacement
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

  scrollAfterUpdate(changes) {
    if (this.hasProactiveTarget && changes.some(({ target }) => target === this.proactiveTarget)) {
      this.updateUnread()
      if (!this.panelTarget.hidden && this.proactiveTarget.childElementCount) this.bodyTarget.scrollTop = 0
    } else {
      this.scrollToBottom()
    }
  }

  updateUnread() {
    if (!this.hasUnreadTarget || !this.hasProactiveTarget) return

    const id = this.proactiveTarget.querySelector("[data-replacement-message]:not([data-replacement-message=''])")
      ?.dataset.replacementMessage
    const storageKey = `${this.element.id}-read-replacement`
    if (id && !this.panelTarget.hidden) this.readReplacement = id
    try {
      if (id && !this.panelTarget.hidden) window.sessionStorage.setItem(storageKey, id)
      else this.readReplacement ||= window.sessionStorage.getItem(storageKey)
    } catch {
      // The in-page marker still clears the badge when storage is unavailable.
    }

    const unread = !!id && id !== this.readReplacement
    this.unreadTarget.hidden = !unread
    this.unreadTarget.textContent = unread ? "1" : ""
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
    const proactive = this.hasProactiveFormTarget && formSubmission.formElement === this.proactiveFormTarget
    if (proactive && !success) this.requestedReplacementKeys = undefined
    const timed = proactive && !!formSubmission.formElement.elements["assistant[timed_cancellation]"]?.value
    if (timed && success) {
      this.refreshBriefing()
      this.submitReplacement()
    } else if (this.queuedReplacement !== undefined) {
      const token = this.queuedReplacement
      this.queuedReplacement = undefined
      this.submitReplacement(token)
    }

    if (success) {
      if (!proactive) this.questionField.value = ""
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
    if (this.hasProactiveTarget) this.proactiveTarget.replaceChildren()
    if (this.hasConversationTokenTarget) {
      const bytes = window.crypto.getRandomValues(new Uint8Array(12))
      this.conversationTokenTarget.value = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("")
    }
    clearTimeout(this.timedReplacement)
    this.timedReplacementKey = undefined
    this.queuedReplacement = undefined
    this.requestedReplacementKeys = undefined
    this.updateUnread()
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
