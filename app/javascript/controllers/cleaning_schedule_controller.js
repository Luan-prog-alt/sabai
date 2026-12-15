import { Controller } from "@hotwired/stimulus"

const clock = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/

function dateFormatter(locale) {
  return new Intl.DateTimeFormat(locale === "pt-BR" ? "pt-BR" : "en-US", {
    weekday: "short", month: "short", day: "numeric", timeZone: "UTC"
  })
}

function minutes(time) {
  const [hours, remainder] = time.split(":").map(Number)
  return hours * 60 + remainder
}

function timeValue(total) {
  return [Math.floor(total / 60), total % 60].map(value => String(value).padStart(2, "0")).join(":")
}

export default class extends Controller {
  static targets = [
    "date", "start", "end", "startsAt", "endsAt", "dateSummary", "timeSummary", "duration", "details", "windowWarning"
  ]
  static values = { duration: Number, locale: { type: String, default: "en" } }

  connect() {
    this.currentDate = this.dateTarget.value
    this.sync()
  }

  startChanged() {
    this.awaitingSuggestion = false
    const start = this.startTarget.value
    if (clock.test(start)) {
      const proposed = minutes(start) + this.durationValue
      const fits = proposed < 24 * 60 && this.fitsTurnover(start, timeValue(proposed))
      this.setTime(this.endTarget, fits ? timeValue(proposed) : "")
    }
    this.periodChanged()
  }

  fitsTurnover(start, end) {
    const event = this.dayEvent()
    if (!event?.windows.length) return !event?.conflict

    const date = this.dateTarget.value
    const window = event.windows.findLast(([checkout]) => checkout.slice(0, 16) <= `${date}T${start}`)
    return window && (!window[1] || `${date}T${end}` <= window[1].slice(0, 16))
  }

  dateChanged() {
    const date = this.dateTarget.value
    this.awaitingSuggestion = date !== this.currentDate && this.dateTarget.validity.valid
    this.currentDate = date
    if (this.applySuggestion()) this.awaitingSuggestion = false
    this.periodChanged()
  }

  calendarLoaded() {
    const month = this.element.querySelector("[data-date-month]")?.dataset.dateMonth
    if (this.awaitingSuggestion && month?.slice(0, 7) === this.currentDate.slice(0, 7)) {
      this.applySuggestion()
      this.awaitingSuggestion = false
    }
    this.sync()
  }

  applySuggestion() {
    const suggestion = this.dayEvent()?.suggestion
    if (!suggestion) return false

    this.setTime(this.startTarget, suggestion[0])
    this.setTime(this.endTarget, suggestion[1])
    return true
  }

  setTime(input, value) {
    input.value = value
    input.dispatchEvent(new Event("time-picker:sync"))
  }

  dayEvent() {
    const day = this.dateTarget.value
    const button = this.element.querySelector(`button[data-day="${day}"]`)
    return button?.dataset.event ? JSON.parse(button.dataset.event) : null
  }

  periodChanged() {
    this.sync()
    this.dispatch("changed")
  }

  endChanged() {
    this.awaitingSuggestion = false
    this.periodChanged()
  }

  sync() {
    const date = this.dateTarget.value
    const start = this.startTarget.value
    const end = this.endTarget.value
    this.startsAtTarget.value = date && clock.test(start) ? `${date}T${start}` : ""
    this.endsAtTarget.value = date && clock.test(end) ? `${date}T${end}` : ""
    if (this.hasDateSummaryTarget) {
      this.dateSummaryTarget.textContent = date ? dateFormatter(this.localeValue).format(new Date(`${date}T00:00:00Z`)) : "—"
    }
    if (this.hasTimeSummaryTarget) this.timeSummaryTarget.textContent = [start, end].filter(time => clock.test(time)).join(" – ") || "—"
    const duration = clock.test(start) && clock.test(end) ? minutes(end) - minutes(start) : 0
    if (this.hasDurationTarget) this.durationTarget.textContent = duration > 0 ? this.formatDuration(duration) : "—"
    const details = this.element.querySelector(`template[data-schedule-details="${date}"]`)
    this.detailsTarget.replaceChildren(...(details ? [details.content.cloneNode(true)] : []))
    this.detailsTarget.hidden = !details
    this.windowWarningTarget.hidden = duration <= 0 || !this.dayEvent()?.windows.length || this.fitsTurnover(start, end)
  }

  formatDuration(total) {
    const hours = Math.floor(total / 60)
    const remainder = total % 60
    return [hours && `${hours}h`, remainder && `${remainder}min`].filter(Boolean).join(" ")
  }
}
