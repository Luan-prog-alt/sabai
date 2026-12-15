import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "checkout", "checkin", "durationHours", "durationMinutes", "bufferHours", "bufferMinutes",
    "preview", "available", "required", "balanceLabel", "balance", "warning"
  ]
  static values = {
    deficitLabel: { type: String, default: "Deficit" },
    remainingLabel: { type: String, default: "Remaining" }
  }

  connect() {
    this.update()
  }

  update() {
    const inputs = [
      this.checkoutTarget, this.checkinTarget, this.durationHoursTarget,
      this.durationMinutesTarget, this.bufferHoursTarget, this.bufferMinutesTarget
    ]
    const cleaning = this.duration(this.durationHoursTarget, this.durationMinutesTarget)
    this.previewTarget.hidden = inputs.some(input => !input.value || !input.validity.valid) || cleaning === 0
    if (this.previewTarget.hidden) return

    const available = Math.max(0, this.clockMinutes(this.checkinTarget) - this.clockMinutes(this.checkoutTarget))
    const required = cleaning + this.duration(this.bufferHoursTarget, this.bufferMinutesTarget)
    const balance = available - required

    this.availableTarget.textContent = this.format(available)
    this.requiredTarget.textContent = this.format(required)
    this.balanceLabelTarget.textContent = balance < 0 ? this.deficitLabelValue : this.remainingLabelValue
    this.balanceTarget.textContent = this.format(Math.abs(balance))
    this.warningTarget.hidden = balance >= 0
  }

  clockMinutes(input) {
    const [hours, minutes] = input.value.split(":").map(Number)
    return hours * 60 + minutes
  }

  duration(hours, minutes) {
    return hours.valueAsNumber * 60 + minutes.valueAsNumber
  }

  format(total) {
    const hours = Math.floor(total / 60)
    const minutes = total % 60
    return [hours && `${hours}h`, minutes && `${minutes}min`].filter(Boolean).join(" ") || "0min"
  }
}
