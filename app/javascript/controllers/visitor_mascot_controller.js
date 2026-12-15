import AssistantMascotController from "controllers/assistant_mascot_controller"

export default class extends AssistantMascotController {
  isQuestion(event) {
    return event.target.matches("textarea[name='visitor_chat[question]']")
  }

  responseTargetConnected(response) {
    // Turbo clones its page snapshots, including the chat history.
    if (response.hasAttribute("data-visitor-mascot-seen")) return

    response.setAttribute("data-visitor-mascot-seen", "")
    super.responseTargetConnected(response)
  }

  react(outcome) {
    if (outcome === "finished") {
      this.reset()
    } else {
      super.react(outcome === "no_answer" ? "no_match" : outcome)
    }
  }
}
