import { Controller } from "@hotwired/stimulus"

const ROTATION_INTERVAL_MS = 5000
const PLACEHOLDER_FADE_MS = 460

export default class extends Controller {
  static targets = ["history"]
  static values = {
    questions: { type: Array, default: [] },
    interval: { type: Number, default: ROTATION_INTERVAL_MS }
  }

  connect() {
    this.questionIndex = 0
    this.observer = new MutationObserver(() => this.showLatestMessage())
    this.observer.observe(this.historyTarget, { childList: true })
    this.showLatestMessage()
    this.initRotatingPlaceholder()
  }

  disconnect() {
    this.observer.disconnect()
    if (this.scrollFrame != null) cancelAnimationFrame(this.scrollFrame)
    this.stopRotation()
  }

  start() {
    this.element.dataset.chatStarted = ""
    this.stopRotation()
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

  pauseRotation(event) {
    if (event && !this.isQuestionField(event.target)) return

    this.stopRotation()
  }

  resumeRotation(event) {
    if (event && !this.isQuestionField(event.target)) return

    const field = this.questionField()
    if (!field || field.value.trim().length > 0) return

    this.applyPlaceholder(field, this.questions()[this.questionIndex])
    this.scheduleRotation()
  }

  visibilityChanged() {
    if (typeof document !== "undefined" && document.visibilityState === "hidden") {
      this.stopRotation()
    } else {
      this.resumeRotation()
    }
  }

  stopRotation() {
    if (this.rotationTimer != null) {
      clearInterval(this.rotationTimer)
      this.rotationTimer = null
    }
    if (this.fadeTimer != null) {
      clearTimeout(this.fadeTimer)
      this.fadeTimer = null
    }
    this.questionField()?.classList?.remove("is-placeholder-fading")
  }

  initRotatingPlaceholder() {
    const questions = this.questions()
    const field = this.questionField()
    if (!field || questions.length === 0) return

    if (!field.value.trim()) this.applyPlaceholder(field, questions[0])
    if (this.canRotate(field)) this.scheduleRotation()
  }

  scheduleRotation() {
    this.stopRotation()
    const questions = this.questions()
    const field = this.questionField()
    if (!field || questions.length < 2 || !this.canRotate(field)) return

    const delay = this.intervalValue > 0 ? this.intervalValue : ROTATION_INTERVAL_MS
    this.rotationTimer = setInterval(() => this.advancePlaceholder(), delay)
  }

  advancePlaceholder() {
    const questions = this.questions()
    const field = this.questionField()
    if (!field || questions.length < 2 || !this.canRotate(field)) {
      this.stopRotation()
      return
    }

    this.questionIndex = (this.questionIndex + 1) % questions.length
    const nextQuestion = questions[this.questionIndex]

    if (field.classList) {
      field.classList.add("is-placeholder-fading")
      this.fadeTimer = setTimeout(() => {
        this.fadeTimer = null
        if (this.canRotate(field)) this.applyPlaceholder(field, nextQuestion)
        field.classList.remove("is-placeholder-fading")
      }, PLACEHOLDER_FADE_MS)
    } else {
      this.applyPlaceholder(field, nextQuestion)
    }
  }

  applyPlaceholder(field, text) {
    if (!field || !text || field.value.trim().length > 0) return

    field.placeholder = text
  }

  canRotate(field) {
    if (!field || field.value.trim().length > 0) return false
    if (this.prefersReducedMotion()) return false
    if (typeof document !== "undefined") {
      if (document.visibilityState === "hidden") return false
      if (document.activeElement === field) return false
    }
    return true
  }

  questions() {
    return Array.isArray(this.questionsValue) ? this.questionsValue.filter((item) => typeof item === "string" && item.trim().length > 0) : []
  }

  questionField() {
    return this.element?.querySelector?.('textarea[name="visitor_chat[question]"]') || null
  }

  isQuestionField(target) {
    return Boolean(target) && target === this.questionField()
  }

  prefersReducedMotion() {
    return typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }
}
