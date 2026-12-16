import { Controller } from "@hotwired/stimulus"

const fields = { street: "Street", neighborhood: "Neighborhood", city: "City", state: "State" }
const messages = {
  invalid: "Enter an 8-digit Brazilian postal code.",
  not_found: "CEP not found. Check the number or enter the address manually.",
  unavailable: "CEP search is unavailable. You can enter the address manually.",
  timeout: "CEP search timed out. Try again or enter the address manually.",
  invalid_response: "CEP search returned an invalid response. Enter the address manually.",
  partial: "This CEP has limited address information. Fill in any missing fields.",
  found: "CEP found. Review the address before saving."
}

function cepDigits(value) {
  return value.replace(/[^0-9]/g, "")
}

export default class extends Controller {
  static targets = ["country", "postalCode", "search", "status", "success", "apply", "street", "neighborhood", "city", "state"]
  static values = { url: String, labels: Object }

  connect() {
    this.countryChanged()
  }

  disconnect() {
    this.request?.abort()
  }

  countryChanged() {
    const input = this.postalCodeTarget
    const brazilian = this.country === "BR"
    input.inputMode = brazilian ? "numeric" : "text"
    if (brazilian) input.maxLength = 9
    else input.removeAttribute("maxlength")
    this.postalCodeChanged()
  }

  postalCodeChanged() {
    if (this.country === "BR") this.formatCep()
    this.resetLookup()
  }

  skipCepSeparator(event) {
    const input = this.postalCodeTarget
    const caret = input.selectionStart
    if (this.country !== "BR" || caret !== input.selectionEnd) return

    // Keep native deletion working on either side of the separator the mask restores.
    if (event.inputType === "deleteContentBackward" && input.value[caret - 1] === "-") {
      input.setSelectionRange(caret - 1, caret - 1)
    } else if (event.inputType === "deleteContentForward" && input.value[caret] === "-") {
      input.setSelectionRange(caret + 1, caret + 1)
    }
  }

  formatCep() {
    const input = this.postalCodeTarget
    const digits = cepDigits(input.value).slice(0, 8)
    const masked = digits.length > 5 ? `${digits.slice(0, 5)}-${digits.slice(5)}` : digits
    if (input.value === masked) return

    const digitsBeforeCaret = cepDigits(input.value.slice(0, input.selectionStart)).length
    const caret = Math.min(masked.length, digitsBeforeCaret + (digitsBeforeCaret > 5 ? 1 : 0))
    input.value = masked
    input.setSelectionRange(caret, caret)
  }

  resetLookup() {
    this.request?.abort()
    this.request = null
    this.suggestion = null
    this.lookupComplete = false
    this.showStatus("")
    this.applyTarget.hidden = true
    this.searchTarget.hidden = this.country !== "BR"
    this.setLoading(false)
  }

  async search() {
    this.resetLookup()
    if (this.country !== "BR") return

    const input = this.postalCodeTarget.value
    const digits = cepDigits(input)
    if (digits.length !== 8) {
      this.showStatus(this.message("invalid"))
      return
    }

    const request = new AbortController()
    this.request = request
    this.setLoading(true)
    this.showStatus(this.message("searching", "Searching for CEP…"), { screenReaderOnly: true })

    try {
      const url = new URL(this.urlValue, window.location.origin)
      url.searchParams.set("cep", digits)
      const response = await fetch(url, { signal: request.signal, cache: "no-store", headers: { Accept: "application/json" } })
      const result = await response.json()
      if (this.request !== request || this.country !== "BR" || this.postalCodeTarget.value !== input) return

      this.showResult(result)
    } catch {
      if (this.request === request) this.showStatus(this.message("unavailable"))
    } finally {
      if (this.request === request) this.setLoading(false)
    }
  }

  showResult({ status, address }) {
    this.showStatus(status === "found" ? "" : this.message(status) || this.message("invalid_response"))
    if (!["found", "partial"].includes(status) || !address) return

    const localizedFields = this.fields()
    this.lookupComplete = status === "found" && Object.keys(localizedFields).every((field) => address[field])
    this.suggestion = {}
    for (const [field, label] of Object.entries(localizedFields)) {
      const value = address[field]
      if (!value) continue

      const input = this[`${field}Target`]
      if (!input.value.trim()) input.value = value
      else if (input.value.trim() !== value) this.suggestion[field] = { label, value }
    }

    const differences = Object.values(this.suggestion)
    this.notifyAddressChange()
    if (!differences.length) {
      if (this.lookupComplete) this.showStatus(this.message("found"), { success: true })
      return
    }

    const summary = differences.map(({ label, value }) => `${label}: ${value}`).join(" · ")
    const context = status === "partial" ? `${this.message("partial")} ` : ""
    const suggested = this.message("suggested_changes", "Suggested changes: {summary}.").replace("{summary}", summary)
    this.showStatus(`${context}${suggested}`)
    this.applyTarget.hidden = false
  }

  apply() {
    for (const [field, { value }] of Object.entries(this.suggestion || {})) {
      this[`${field}Target`].value = value
    }
    this.suggestion = null
    this.applyTarget.hidden = true
    this.showStatus(this.lookupComplete ? this.message("found") : this.message("partial"), { success: this.lookupComplete })
    this.postalCodeTarget.focus()
    this.notifyAddressChange()
  }

  notifyAddressChange() {
    this.postalCodeTarget.dispatchEvent(new Event("property-address:changed", { bubbles: true }))
  }

  addressChanged() {
    if (!this.successTarget.hidden) this.showStatus("")
  }

  showStatus(message, { success = false, screenReaderOnly = success } = {}) {
    this.successTarget.hidden = !success
    this.statusTarget.classList.toggle("visually-hidden", screenReaderOnly)
    this.statusTarget.textContent = message
  }

  setLoading(loading) {
    this.searchTarget.disabled = loading
    this.searchTarget.setAttribute("aria-busy", String(loading))
  }

  get country() {
    return this.countryTarget.value.trim().toUpperCase()
  }

  fields() {
    return this.hasLabelsValue && this.labelsValue.fields ? this.labelsValue.fields : fields
  }

  message(key, fallback = messages[key]) {
    return this.hasLabelsValue && this.labelsValue.messages?.[key] ? this.labelsValue.messages[key] : fallback
  }
}
