import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "toggle", "panel", "hours", "minutes", "shortcut"]

  connect() {
    this.toggleTarget.hidden = false
    this.sync()
  }

  sync() {
    const time = this.inputTarget.value.match(/^([01][0-9]|2[0-3]):([0-5][0-9])$/)
    this.hoursTarget.value = time?.[1] || "00"
    this.minutesTarget.value = time?.[2] || "00"
    this.shortcutTargets.forEach(button => {
      button.setAttribute("aria-pressed", String(button.dataset.minute === time?.[2]))
    })
  }

  select() {
    this.inputTarget.value = `${this.hoursTarget.value}:${this.minutesTarget.value}`
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  selectShortcut(event) {
    this.minutesTarget.value = event.currentTarget.dataset.minute
    this.select()
  }

  toggle() {
    if (!this.panelTarget.hidden) return this.close()

    this.sync()
    this.panelTarget.hidden = false
    this.toggleTarget.setAttribute("aria-expanded", "true")
    this.hoursTarget.focus()
  }

  close() {
    this.panelTarget.hidden = true
    this.toggleTarget.setAttribute("aria-expanded", "false")
  }

  finish() {
    this.close()
    this.toggleTarget.focus()
  }

  escape(event) {
    if (this.panelTarget.hidden) return

    event.stopPropagation()
    this.finish()
  }

  leave(event) {
    if (event.relatedTarget && !this.element.contains(event.relatedTarget)) this.close()
  }

  dismiss(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
