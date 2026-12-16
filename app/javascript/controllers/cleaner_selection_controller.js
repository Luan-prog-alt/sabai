import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["choice", "name", "price", "summary", "propertySwitch", "confirm", "results", "request", "stale"]
  static values = { chooseLabel: { type: String, default: "Choose a cleaner" } }

  connect() {
    this.update()

    this.summaryObserver = new ResizeObserver(() => this.fitSummary())
    this.summaryObserver.observe(this.summaryTarget)
    if (this.scrollPanel) this.summaryObserver.observe(this.scrollPanel)
    this.fitSummary()
  }

  disconnect() {
    this.summaryObserver.disconnect()
  }

  fitSummary() {
    const summary = this.summaryTarget
    const gutter = parseFloat(getComputedStyle(summary).insetBlockStart)
    const height = this.scrollPanel?.clientHeight ?? window.innerHeight
    summary.toggleAttribute("data-fits-viewport", summary.offsetHeight + gutter * 2 <= height)
  }

  get scrollPanel() {
    return this.element.closest(".sabai-workspace-persistent .sabai-workspace-content")
  }

  clearIfSelected(event) {
    const choice = event.currentTarget.control ?? event.currentTarget
    if (!choice.checked) return

    event.preventDefault()
    choice.checked = false
    choice.dispatchEvent(new Event("change", { bubbles: true }))
  }

  update() {
    if (this.element.dataset.bulkActive) return

    const selected = this.choiceTargets.find((choice) => choice.checked)
    this.nameTarget.textContent = selected?.dataset.name || this.chooseLabelValue
    this.priceTargets.forEach((price) => {
      price.textContent = selected?.dataset.price || "—"
    })
    if (this.hasConfirmTarget) this.confirmTarget.disabled = !selected
  }

  switchProperty(event) {
    if (this.element.dataset.bulkActive) return

    this.invalidate()
    event.currentTarget.form.requestSubmit(this.propertySwitchTarget)
  }

  invalidate() {
    if (this.element.dataset.bulkActive) return

    this.choiceTargets.forEach(choice => { choice.checked = false })
    this.update()
    this.resultsTarget.hidden = true
    this.staleTarget.hidden = false
    if (this.hasRequestTarget) this.requestTarget.hidden = true
  }
}
