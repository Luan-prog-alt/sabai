import { Controller } from "@hotwired/stimulus"

const answerStates = {
  answered: "success", data: "success", social: "success", clarification: "confused",
  no_match: "confused", invalid: "confused", partial: "confused", outside: "confused",
  blocked: "worried", rate_limited: "worried", transport_error: "worried"
}

export default class extends Controller {
  static targets = ["figure", "response"]

  seenResponses = new WeakSet()
  state = "idle"

  disconnect() {
    if (this.timer) this.reset()
  }

  hover() {
    if (this.state === "idle") this.show("hover")
  }

  rest() {
    if (this.state === "hover") this.show("idle")
  }

  listen(event) {
    if (!this.pending && !this.timer && this.isQuestion(event)) this.show("listening")
  }

  leave(event) {
    if (this.state === "listening" && this.isQuestion(event)) this.show("idle")
  }

  start() {
    clearTimeout(this.timer)
    this.timer = null
    this.pending = true
    this.show("thinking")
  }

  finish({ detail: { success, fetchResponse } }) {
    if (!this.pending || fetchResponse?.contentType?.includes("text/vnd.turbo-stream.html")) return

    if (success) this.reset()
    else this.react("transport_error")
  }

  responseTargetConnected(response) {
    if (this.seenResponses.has(response)) return

    this.seenResponses.add(response)
    // The nested SVG controller also needs to connect on an initial HTML response.
    queueMicrotask(() => {
      if (response.isConnected && this.element.contains(response)) this.react(response.dataset.assistantOutcome)
    })
  }

  react(outcome) {
    if (!Object.hasOwn(answerStates, outcome)) return

    this.pending = false
    clearTimeout(this.timer)
    this.timer = null
    const state = answerStates[outcome]
    this.show(state)
    if (state !== "success") {
      this.hadFailure = true
      return
    }

    this.timer = setTimeout(() => {
      if (this.hadFailure) {
        this.hadFailure = false
        this.show("relieved")
        this.timer = setTimeout(() => this.reset(), 650)
      } else {
        this.reset()
      }
    }, 950)
  }

  reset() {
    clearTimeout(this.timer)
    this.timer = null
    this.pending = false
    this.hadFailure = false
    this.show("idle")
  }

  isQuestion(event) {
    return event.target.matches("textarea[name='assistant[question]']")
  }

  show(state) {
    this.state = state
    for (const figure of this.figureTargets) {
      figure.querySelector("svg").dispatchEvent(new CustomEvent("sabai-mascot:state", { detail: { state } }))
    }
  }
}
