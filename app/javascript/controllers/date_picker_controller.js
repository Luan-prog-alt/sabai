import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "toggle", "panel", "frame"]
  static values = { url: String }

  connect() {
    this.toggleTarget.hidden = false
    this.markSelection()
  }

  toggle() {
    if (!this.panelTarget.hidden) return this.close()

    this.panelTarget.hidden = false
    this.toggleTarget.setAttribute("aria-expanded", "true")
    this.sync()
    this.focusDate()
  }

  choose(event) {
    this.inputTarget.value = event.currentTarget.dataset.day
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.finish()
  }

  sync() {
    this.markSelection()
    const value = this.inputTarget.value
    const displayed = this.frameTarget.querySelector("[data-date-month]")?.dataset.dateMonth
    if (!value || !this.inputTarget.validity.valid || value.slice(0, 7) === displayed?.slice(0, 7)) return

    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("calendar_date", value)
    this.frameTarget.src = url.href
  }

  loaded() {
    this.markSelection()
    this.dispatch("loaded")
    if (!this.panelTarget.hidden) this.focusDate()
  }

  markSelection() {
    this.frameTarget.querySelectorAll("button[data-day]").forEach(button => {
      button.setAttribute("aria-pressed", String(button.dataset.day === this.inputTarget.value))
      button.tabIndex = -1
    })
    const active = this.preferredDay()
    if (active) active.tabIndex = 0
  }

  preferredDay() {
    const selected = this.frameTarget.querySelector('button[aria-pressed="true"]:not(:disabled)')
    const today = this.frameTarget.querySelector('button[aria-current="date"]:not(:disabled)')
    const first = this.frameTarget.querySelector("button[data-day]:not(:disabled)")
    return selected || today || first
  }

  focusDate() {
    this.preferredDay()?.focus()
  }

  navigate(event) {
    if (!event.target.matches("button[data-day]")) return

    const offsets = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 }
    if (!(event.key in offsets)) return

    event.preventDefault()
    const days = [...this.frameTarget.querySelectorAll("button[data-day]")]
    const next = days[days.indexOf(event.target) + offsets[event.key]]
    if (next && !next.disabled) {
      event.target.tabIndex = -1
      next.tabIndex = 0
      next.focus()
    }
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

  dismiss(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
