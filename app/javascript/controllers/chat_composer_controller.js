import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["field", "form", "history", "loading", "loadingText", "notice", "submit"]
  static values = {
    socialLocales: Object,
    mode: String,
    userLabelEn: String,
    userLabelPtBr: String,
    thinkingEn: String,
    thinkingPtBr: String,
    transportErrorEn: String,
    transportErrorPtBr: String
  }

  // Keep transient labels aligned with AssistantLanguage.detect without sending another request.
  static portugueseWords = new Set([
    "achar", "acho", "agenda", "agendar", "ajuda", "anfitriao", "aqui", "as", "ate", "busca", "buscar",
    "chamado", "consigo", "contratar", "da", "das", "de", "diarista", "do", "dos", "e", "ela", "ele",
    "encontrar", "encontro", "essa", "esta", "eu", "existe", "fala", "faxina", "foi", "funciona",
    "funcionalidade", "ganho", "hoje", "horario", "integra", "integracao", "integracoes", "limpar",
    "limpeza", "limpezas", "mais", "meu", "minha", "muito", "na", "nas", "nao", "no", "nos", "o",
    "oferece", "onde", "os", "para", "pagamentos", "pelo", "permite", "por", "possui", "posso", "pode",
    "preco", "profissionais", "qual", "quais", "quando", "quanto", "que", "quero", "recurso", "recursos",
    "recebo", "reembolso", "suporta", "tem", "tenho", "uma", "vagas", "voce"
  ])
  static englishWords = new Set([
    "about", "am", "and", "are", "book", "can", "could", "do", "does", "feature", "features", "find", "for",
    "from", "get", "has", "have", "hire", "how", "i", "integrate", "integration", "is", "more", "my", "need",
    "on", "please", "see", "should", "support", "the", "their", "this", "to", "was", "what", "when", "where",
    "which", "who", "why", "will", "with", "you", "your"
  ])
  static portugueseOpeners = new Set(["como", "onde", "quando", "qual", "quais", "quanto"])
  static englishOpeners = new Set(["can", "could", "do", "does", "how", "is", "what", "when", "where", "which", "who", "why", "will"])

  connect() {
    this.outcomesBefore = new Set(this.element.querySelectorAll("[data-assistant-outcome]"))
    this.observer = new MutationObserver(() => this.reconcile())
    this.observer.observe(this.element, { childList: true, subtree: true })
  }

  disconnect() {
    this.formSubmission?.stop()
    this.observer?.disconnect()
    this.clearPending()
  }

  submitOnEnter(event) {
    if (event.target !== this.fieldTarget || event.key !== "Enter") return
    if (event.shiftKey) return
    if (event.isComposing || event.keyCode === 229) return

    event.preventDefault()
    this.requestSubmit()
  }

  requestSubmit() {
    if (!this.pending) this.formTarget.requestSubmit()
  }

  submit(event) {
    if (event.target !== this.formTarget) return
    if (this.pending) {
      event.preventDefault()
      return
    }

    this.pending = true
    this.submittedQuestion = this.fieldTarget.value
    this.locale = this.localeForQuestion(this.submittedQuestion)
    this.loadingTextTarget.textContent = this.locale === "pt-BR" ? this.thinkingPtBrValue : this.thinkingEnValue
    this.focusedAtSubmit = document.activeElement === this.fieldTarget
    this.outcomesBefore = new Set(this.element.querySelectorAll("[data-assistant-outcome]"))
    this.noticeTarget.replaceChildren()
    this.appendOptimisticMessage()
    this.setBusy(true)
    this.loadingTarget.hidden = false
    this.scrollLatest()
  }

  start({ detail: { formSubmission } }) {
    if (!this.pending || formSubmission.formElement !== this.formTarget) return

    this.formSubmission = formSubmission
    // Turbo has already built its FormData body before dispatching turbo:submit-start.
    this.fieldTarget.value = ""
  }

  finish({ detail: { formSubmission, fetchResponse } }) {
    if (!this.pending || this.formSubmission !== formSubmission) return
    if (this.followRedirect(fetchResponse)) return

    const renderedOutcome = this.hasRenderedOutcome()
    if (renderedOutcome) {
      this.complete()
    } else if (!fetchResponse) {
      this.fail()
    } else {
      this.finishTimer = setTimeout(() => {
        this.finishTimer = null
        if (!this.pending) return
        if (this.hasRenderedOutcome()) this.complete()
        else this.fail()
      }, 1200)
    }
  }

  cancel() {
    this.formSubmission?.stop()
    this.clearPending()
  }

  reset() {
    this.formSubmission?.stop()
    this.clearPending()
    if (this.hasFieldTarget) this.fieldTarget.value = ""
    this.noticeTarget.replaceChildren()
  }

  reconcile() {
    if (this.pending && this.hasRenderedOutcome()) this.complete()
  }

  hasRenderedOutcome() {
    return [...this.element.querySelectorAll("[data-assistant-outcome]")]
      .some((outcome) => !this.outcomesBefore.has(outcome))
  }

  appendOptimisticMessage() {
    const item = document.createElement("li")
    item.dataset.chatOptimistic = ""

    const message = document.createElement("p")
    if (this.modeValue === "assistant") {
      message.className = "sabai-assistant-float__question"
      const label = document.createElement("strong")
      label.textContent = this.locale === "pt-BR" ? this.userLabelPtBrValue : this.userLabelEnValue
      message.append(label, document.createElement("br"), document.createTextNode(this.submittedQuestion))
    } else {
      item.className = "sabai-message sabai-message-own sabai-chat-optimistic"
      message.className = "sabai-message-body"
      message.textContent = this.submittedQuestion
    }

    item.append(message)
    this.historyTarget.append(item)
    this.optimisticMessage = item
  }

  complete() {
    this.clearFinishTimer()
    this.optimisticMessage?.remove()
    this.optimisticMessage = null
    this.pending = false
    this.formSubmission = null
    this.submittedQuestion = ""
    this.loadingTarget.hidden = true
    this.setBusy(false)
    this.scrollLatest()
    this.restoreFocus()
  }

  restoreAfterFailure() {
    this.clearFinishTimer()
    const question = this.submittedQuestion
    this.optimisticMessage?.remove()
    this.optimisticMessage = null
    this.pending = false
    this.formSubmission = null
    this.loadingTarget.hidden = true
    this.setBusy(false)
    this.fieldTarget.value = question
    this.submittedQuestion = ""
    this.restoreFocus()
  }

  showTransportError() {
    const alert = document.createElement("p")
    alert.setAttribute("role", "alert")
    alert.className = "sabai-chat-error"
    alert.textContent = this.locale === "pt-BR" ? this.transportErrorPtBrValue : this.transportErrorEnValue
    this.noticeTarget.replaceChildren(alert)
  }

  fail() {
    this.restoreAfterFailure()
    this.showTransportError()
  }

  followRedirect(fetchResponse) {
    if (!fetchResponse?.response?.redirected) return false

    const destination = new URL(fetchResponse.response.url, window.location.href)
    const source = new URL(this.formTarget.action, window.location.href)
    if (destination.origin !== window.location.origin || destination.pathname === source.pathname) return false

    this.cancel()
    window.location.assign(destination.href)
    return true
  }

  clearPending() {
    this.clearFinishTimer()
    this.pending = false
    this.formSubmission = null
    this.optimisticMessage?.remove()
    this.optimisticMessage = null
    this.submittedQuestion = ""
    this.locale = null
    this.focusedAtSubmit = false
    if (this.hasLoadingTarget) this.loadingTarget.hidden = true
    if (this.hasSubmitTarget) this.submitTarget.disabled = false
    if (this.hasFieldTarget) this.fieldTarget.readOnly = false
  }

  localeForQuestion(question) {
    const clean = question.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase()
    const social = clean.replace(/[!?.,]+/g, " ").trim().replace(/\s+/g, " ").replace(/\s+sabai$/, "")
    const socialLocales = this.socialLocalesValue || {}
    if (Object.hasOwn(socialLocales, social)) return socialLocales[social]

    const parts = clean.split(/[!?.,;]+/).map((part) => part.trim().replace(/\s+/g, " ").replace(/\s+sabai$/, ""))
      .filter(Boolean)
    if (parts.length > 1 && parts.every((part) => Object.hasOwn(socialLocales, part) || ["ok", "okay"].includes(part))) {
      const locales = new Set(parts.filter((part) => Object.hasOwn(socialLocales, part)).map((part) => socialLocales[part]))
      return locales.size === 1 ? locales.values().next().value : this.element.lang || "en"
    }

    const words = clean.match(/[a-z]+/g) || []
    if (this.constructor.portugueseOpeners.has(words[0])) return "pt-BR"
    if (this.constructor.englishOpeners.has(words[0])) return "en"

    const portugueseScore = words.filter((word) => this.constructor.portugueseWords.has(word)).length +
      (/[áàâãéêíóôõúç]/i.test(question) ? 1 : 0)
    const englishScore = words.filter((word) => this.constructor.englishWords.has(word)).length
    if (portugueseScore > 0 && portugueseScore >= englishScore) return "pt-BR"
    return englishScore > 0 ? "en" : this.element.lang || "en"
  }

  clearFinishTimer() {
    if (this.finishTimer == null) return
    clearTimeout(this.finishTimer)
    this.finishTimer = null
  }

  setBusy(busy) {
    if (this.hasFieldTarget) this.fieldTarget.readOnly = busy
    if (this.hasSubmitTarget) this.submitTarget.disabled = busy
  }

  scrollLatest() {
    const scroller = this.historyTarget.closest(".sabai-assistant-float__body") || this.historyTarget
    scroller.scrollTop = scroller.scrollHeight
  }

  restoreFocus() {
    if (!this.focusedAtSubmit || !this.hasFieldTarget || this.element.closest("[hidden]") ||
      this.element.querySelector("[role='dialog'][hidden]")) return
    const active = document.activeElement
    if (active && active !== document.body && active.isConnected && active !== this.fieldTarget) return
    this.fieldTarget.focus({ preventScroll: true })
  }
}
