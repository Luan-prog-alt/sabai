import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dropdown", "checkbox", "count", "option", "empty"]
  static values = { selectedTemplate: { type: String, default: "{count} selected" } }

  search(event) {
    const query = this.normalize(event.currentTarget.value.trim())
    this.optionTargets.forEach((option) => {
      option.hidden = !this.normalize(option.textContent).includes(query)
    })
    this.emptyTarget.hidden = this.optionTargets.some((option) => !option.hidden)
  }

  selectAll() {
    this.setSelection(true)
  }

  clearAll() {
    this.setSelection(false)
  }

  setSelection(checked) {
    this.checkboxTargets.forEach((checkbox) => { checkbox.checked = checked })
    this.update()
  }

  update() {
    const selected = this.checkboxTargets.filter((checkbox) => checkbox.checked).length
    this.countTarget.textContent = this.selectedTemplateValue.replace("{count}", String(selected))
    this.element.requestSubmit()
  }

  dismiss(event) {
    if (!this.element.contains(event.target)) this.dropdownTarget.open = false
  }

  escape(event) {
    if (!this.dropdownTarget.open) return

    event.stopPropagation()
    this.dropdownTarget.open = false
    this.dropdownTarget.querySelector("summary").focus()
  }

  normalize(value) {
    return value.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase()
  }
}
