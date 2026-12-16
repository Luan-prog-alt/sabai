import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const money = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" })

function dateFormatter(locale) {
  return new Intl.DateTimeFormat(locale === "pt-BR" ? "pt-BR" : "en-US", {
    month: "short", day: "numeric", timeZone: "UTC"
  })
}

function minutes(value) {
  const [hours, remainder] = value.slice(11, 16).split(":").map(Number)
  return hours * 60 + remainder
}

export default class extends Controller {
  static targets = [
    "property", "propertySummary", "first", "periods", "panels", "tabs", "addButton", "singleSummary",
    "bulkForm", "summary", "total", "submit", "error", "periodTemplate", "summaryTemplate", "singleRequestTemplate",
    "singleSearch", "searchButton"
  ]
  static values = {
    newUrl: String, availabilityUrl: String, submitUrl: String, limit: Number,
    locale: { type: String, default: "en" }, labels: Object
  }

  connect() {
    this.pending = false
    this.sent = false
    this.switching = false
    this.lastSlot = 0
    this.activeSlot = "0"
    this.propertyId = this.propertyTarget.value
    this.slots = new Map()
    this.register("0", this.firstTarget, this.panelsTarget.querySelector("[data-bulk-panel='0']"))
    this.addButtonTarget.hidden = false
  }

  disconnect() {
    this.slots.forEach(slot => slot.request?.abort())
    this.propertyRequest?.abort()
    this.submission?.abort()
  }

  register(id, editor, panel) {
    const summary = this.summaryTemplateTarget.content.firstElementChild.cloneNode(true)
    this.summaryTarget.append(summary)
    const slot = { id, editor, panel, summary }
    if (panel.querySelector('[data-search-complete="true"]')) slot.searchedPeriod = this.periodKey(slot)
    this.slots.set(id, slot)
  }

  get active() {
    return this.slots.size > 1
  }

  add() {
    if (this.pending || this.switching || this.slots.size >= this.limitValue) return

    if (!this.active) {
      const first = this.slots.get("0")
      first.summary.querySelector("[data-period-note]").value =
        this.singleSummaryTarget.querySelector("textarea")?.value || first.summary.querySelector("[data-period-note]").value
      this.element.dataset.bulkActive = "true"
      this.singleSummaryTarget.hidden = true
      this.bulkFormTarget.hidden = false
      this.tabsTarget.hidden = false
      this.singleSearchTarget.hidden = true
      this.searchButtonTarget.hidden = false
      this.element.querySelector("[data-cleaner-selection-target='stale']").hidden = true
    }

    const id = String(++this.lastSlot)
    const fragment = document.createElement("template")
    fragment.innerHTML = this.periodTemplateTarget.innerHTML.replaceAll("__SLOT__", id)
    const editor = fragment.content.firstElementChild
    this.configureEditor(editor)
    this.periodsTarget.append(editor)
    const panel = document.createElement("div")
    panel.id = `bulk-cleaning-panel-${id}`
    panel.dataset.bulkPanel = id
    this.panelsTarget.append(panel)
    this.register(id, editor, panel)
    this.selectTab(id)
    editor.querySelector("input[type=date]").focus()
  }

  remove(event) {
    if (this.pending || this.switching) return

    const id = event.currentTarget.closest("[data-bulk-slot]").dataset.bulkSlot
    const slot = this.slots.get(id)
    slot.request?.abort()
    slot.editor.remove()
    slot.panel.remove()
    slot.summary.remove()
    this.slots.delete(id)
    this.errorTarget.hidden = true

    if (this.active) {
      this.selectTab(this.activeSlot === id ? "0" : this.activeSlot)
    } else {
      this.restoreSingle()
    }
    this.addButtonTarget.focus()
  }

  beforeCache() {
    if (!this.active) return

    this.element.querySelector(".sabai-find-comparison").inert = false
    this.bulkFormTarget.inert = false
    for (const slot of [...this.slots.values()].slice(1)) {
      slot.request?.abort()
      slot.editor.remove()
      slot.panel.remove()
      slot.summary.remove()
      this.slots.delete(slot.id)
    }
    this.restoreSingle()
  }

  restoreSingle() {
    const slot = this.slots.get("0")
    delete this.element.dataset.bulkActive
    this.activeSlot = "0"
    this.bulkFormTarget.hidden = true
    this.singleSummaryTarget.hidden = false
    this.tabsTarget.hidden = true
    this.singleSearchTarget.hidden = false
    this.searchButtonTarget.hidden = true
    this.addButtonTarget.disabled = false
    slot.panel.hidden = false
    slot.panel.removeAttribute("role")
    slot.panel.removeAttribute("aria-labelledby")

    const choices = slot.panel.querySelectorAll("input[type=radio]")
    let form = this.singleSummaryTarget.querySelector("#cleaning-request")
    if (choices.length && !form) {
      form = this.singleRequestTemplateTarget.content.firstElementChild.cloneNode(true)
      this.singleSummaryTarget.append(form)
    }
    if (form) {
      const period = this.period(slot)
      form.action = this.firstTarget.action.replace(/\/new$/, "")
      form.hidden = !choices.length
      form.elements.namedItem("booking[starts_at]").value = period.starts_at
      form.elements.namedItem("booking[ends_at]").value = period.ends_at
      form.elements.namedItem("booking[note]").value = period.note
    }
    choices.forEach(choice => {
      choice.name = "booking[cleaner_id]"
      choice.setAttribute("form", "cleaning-request")
    })
    this.dispatch("single")
  }

  slotFor(element) {
    return this.slots.get(element.closest("[data-bulk-slot]")?.dataset.bulkSlot || "0")
  }

  period(slot) {
    const fields = this.editorForm(slot).elements
    return {
      starts_at: fields.namedItem("starts_at").value,
      ends_at: fields.namedItem("ends_at").value,
      cleaner_id: this.selected(slot)?.value || "",
      note: slot.summary.querySelector("[data-period-note]").value
    }
  }

  editorForm(slot) {
    return slot.editor.querySelector("form") || slot.editor
  }

  periodKey(slot) {
    const { starts_at, ends_at } = this.period(slot)
    return `${starts_at}/${ends_at}`
  }

  selected(slot) {
    return slot.panel.querySelector("input[type=radio]:checked")
  }

  async search(event) {
    if (!this.active) return

    event.preventDefault()
    if (this.pending || this.switching) return

    const outdated = [...this.slots.values()].filter(slot => !slot.request && slot.searchedPeriod !== this.periodKey(slot))
    const ready = outdated.filter(slot => {
      if (this.editorForm(slot).checkValidity()) return true

      this.message(slot, this.label("complete_period", "Complete the date and times for this cleaning."))
      return false
    })
    if (ready.length && !ready.some(slot => slot.id === this.activeSlot)) this.activeSlot = ready[0].id
    await Promise.all(ready.map(slot => this.searchPeriod(slot)))
    this.update()
  }

  async searchPeriod(slot) {
    const { starts_at, ends_at } = this.period(slot)
    const periodKey = this.periodKey(slot)
    const reviewChoice = slot.reviewChoice
    const url = new URL(this.availabilityUrlValue, window.location.origin)
    url.search = new URLSearchParams({ starts_at, ends_at, slot: slot.id })
    this.invalidate(slot)
    slot.reviewChoice = reviewChoice
    const request = new AbortController()
    slot.request = request
    slot.requestedPeriod = periodKey
    this.message(slot, this.label("searching", "Searching for cleaners…"))
    this.update()

    try {
      const response = await fetch(url, { signal: request.signal, cache: "no-store" })
      if (!response.ok) throw new Error()
      const html = await response.text()
      if (!request.signal.aborted) {
        slot.panel.innerHTML = html
        if (slot.panel.querySelector('[data-search-complete="true"]')) slot.searchedPeriod = periodKey
        const availableAgain = [...slot.panel.querySelectorAll("input[type=radio]")]
          .find(choice => choice.value === reviewChoice?.id)
        if (availableAgain) {
          availableAgain.checked = true
          slot.reviewChoice = null
        }
      }
    } catch {
      if (!request.signal.aborted) this.message(slot, this.label("load_error", "Could not load cleaners. Try searching again."))
    } finally {
      if (slot.request === request) {
        slot.request = null
        this.update()
      }
    }
  }

  changed(event) {
    if (!this.active) return

    const slot = this.slotFor(event.target)
    if (this.periodKey(slot) === (slot.request ? slot.requestedPeriod : slot.searchedPeriod)) return

    this.invalidate(slot)
    this.message(slot, this.label("search_again_period", "Search again to see cleaners for this period."))
    this.update()
  }

  invalidate(slot) {
    slot.request?.abort()
    slot.request = null
    slot.searchedPeriod = null
    slot.reviewChoice = null
    slot.panel.replaceChildren()
    this.setPeriodError(slot, "")
    this.errorTarget.hidden = true
  }

  message(slot, text) {
    const message = document.createElement("p")
    message.className = "sabai-empty"
    message.textContent = text
    slot.panel.replaceChildren(message)
  }

  selectionChanged(event) {
    if (this.active && event.target.matches("input[type=radio].sabai-cleaner-radio")) {
      this.slots.get(event.target.closest("[data-bulk-panel]").dataset.bulkPanel).reviewChoice = null
      this.update()
    }
  }

  selectTab(id, focus = false) {
    this.activeSlot = id
    this.update()
    if (focus) this.tabsTarget.querySelector(`[data-slot="${id}"]`).focus()
  }

  activateTab(event) {
    this.selectTab(event.currentTarget.dataset.slot, true)
  }

  navigateTabs(event) {
    const ids = [...this.slots.keys()]
    const index = ids.indexOf(this.activeSlot)
    const offsets = { ArrowLeft: -1, ArrowRight: 1, Home: -index, End: ids.length - index - 1 }
    if (!(event.key in offsets)) return

    event.preventDefault()
    this.selectTab(ids[(index + offsets[event.key] + ids.length) % ids.length], true)
  }

  update() {
    if (!this.active) return

    let total = 0
    let selectedCount = 0
    const tabs = [...this.slots.values()].map((slot, index) => {
      const selected = this.selected(slot)
      if (selected) {
        total += Number(selected.dataset.amount)
        selectedCount++
      }

      const title = this.title(slot, index)
      this.updateSummary(slot, title, selected)
      return this.tab(slot, title)
    })
    this.tabsTarget.replaceChildren(...tabs)
    this.totalTarget.textContent = money.format(total)
    this.submitTarget.textContent = this.formatLabel("request_cleanings", "Request {count} cleanings", { count: this.slots.size })
    this.submitTarget.disabled = this.pending || this.switching || selectedCount !== this.slots.size
    this.addButtonTarget.disabled = this.slots.size >= this.limitValue || this.pending || this.switching
    this.searchButtonTarget.disabled = this.pending || this.switching ||
      [...this.slots.values()].every(slot => slot.request || slot.searchedPeriod === this.periodKey(slot))
  }

  title(slot, index) {
    const { starts_at, ends_at } = this.period(slot)
    if (!starts_at || !ends_at) return this.formatLabel("cleaning_number", "Cleaning {index}", { index: index + 1 })

    const date = dateFormatter(this.localeValue).format(new Date(`${starts_at.slice(0, 10)}T00:00:00Z`))
    return `${date} · ${starts_at.slice(11, 16)}–${ends_at.slice(11, 16)}`
  }

  updateSummary(slot, title, selected) {
    const heading = slot.editor.querySelector("[data-period-label]")
    if (heading) heading.textContent = title
    slot.summary.querySelector("[data-period-title]").textContent = title
    const note = slot.summary.querySelector("textarea")
    note.setAttribute("aria-label", this.formatLabel("notes_for_title", "Notes for {title}", { title }))
    const { starts_at, ends_at } = this.period(slot)
    const duration = minutes(ends_at) - minutes(starts_at)
    const hours = Math.floor(duration / 60)
    const remainder = duration % 60
    slot.summary.querySelector("[data-period-duration]").textContent = duration > 0 ?
      [hours && `${hours}h`, remainder && `${remainder}min`].filter(Boolean).join(" ") : ""
    slot.summary.querySelector("[data-period-cleaner]").textContent = selected ?
      `${selected.dataset.name} · ${selected.dataset.price}` :
      (slot.reviewChoice ? this.formatLabel("review_suffix", "{name} · Review", { name: slot.reviewChoice.name }) : this.label("choose_cleaner", "Choose a cleaner"))
  }

  tab(slot, title) {
    const active = slot.id === this.activeSlot
    const button = document.createElement("button")
    button.type = "button"
    button.id = `bulk-cleaning-tab-${slot.id}`
    button.dataset.slot = slot.id
    button.dataset.action = "bulk-cleaning#activateTab"
    button.setAttribute("role", "tab")
    button.setAttribute("aria-selected", String(active))
    button.setAttribute("aria-controls", slot.panel.id)
    button.tabIndex = active ? 0 : -1
    const count = slot.panel.querySelector("[data-available-count]")?.dataset.availableCount
    const selected = this.selected(slot)
    const status = selected ? this.label("selected_suffix", " · Selected") : ""
    const available = count === undefined ? "" : this.formatLabel("available_suffix", " · {count} available", { count })
    button.textContent = `${title}${available}${status}`
    if (selected) button.dataset.cleanerSelected = ""
    slot.panel.hidden = !active
    slot.panel.setAttribute("role", "tabpanel")
    slot.panel.setAttribute("aria-labelledby", button.id)
    return button
  }

  async switchProperty(event) {
    if (!this.active) return

    event.stopImmediatePropagation()
    const property = event.currentTarget
    const url = property.selectedOptions[0].dataset.url
    this.propertyRequest?.abort()
    const request = new AbortController()
    this.propertyRequest = request
    this.switching = true
    this.slots.forEach(slot => {
      this.invalidate(slot)
      this.message(slot, this.label("search_after_property", "Search again after changing the property."))
    })
    this.update()

    try {
      const response = await fetch(url, { signal: request.signal })
      if (!response.ok) throw new Error()
      const page = new DOMParser().parseFromString(await response.text(), "text/html")
      const next = page.querySelector("[data-bulk-cleaning-new-url-value]")
      if (!next) throw new Error()
      if (request.signal.aborted) return

      this.propertyId = property.value
      this.newUrlValue = next.dataset.bulkCleaningNewUrlValue
      this.availabilityUrlValue = next.dataset.bulkCleaningAvailabilityUrlValue
      this.submitUrlValue = next.dataset.bulkCleaningSubmitUrlValue
      this.element.dataset.cleaningScheduleDurationValue = next.dataset.cleaningScheduleDurationValue
      this.bulkFormTarget.action = this.submitUrlValue
      this.propertySummaryTarget.replaceChildren(...next.querySelector('[data-bulk-cleaning-target="propertySummary"]').childNodes)
      this.slots.forEach(slot => this.configureEditor(slot.editor, true))
    } catch {
      if (!request.signal.aborted) {
        property.value = this.propertyId
        this.showError(this.label("property_change_error", "Could not change the property. Please try again."))
      }
    } finally {
      if (this.propertyRequest === request) {
        this.switching = false
        this.update()
      }
    }
  }

  configureEditor(editor, reloadCalendar = false) {
    const form = editor.querySelector("form") || editor
    form.action = this.newUrlValue
    editor.dataset.cleaningScheduleDurationValue = this.element.dataset.cleaningScheduleDurationValue
    const picker = editor.querySelector("[data-date-picker-url-value]")
    const changedProperty = picker.dataset.datePickerUrlValue !== this.newUrlValue
    picker.dataset.datePickerUrlValue = this.newUrlValue
    if (reloadCalendar || changedProperty) {
      const frame = picker.querySelector("turbo-frame")
      frame.replaceChildren()
      frame.dispatchEvent(new CustomEvent("date-picker:loaded", { bubbles: true }))
      const url = new URL(this.newUrlValue, window.location.origin)
      const date = editor.querySelector("input[type=date]").value
      if (date) url.searchParams.set("calendar_date", date)
      frame.src = url.href
    }
  }

  async submit(event) {
    event.preventDefault()
    if (this.pending || this.submitTarget.disabled) return

    const slots = [...this.slots.values()]
    this.pending = true
    this.submission = new AbortController()
    this.errorTarget.hidden = true
    this.element.querySelector(".sabai-find-comparison").inert = true
    this.bulkFormTarget.inert = true
    this.update()

    try {
      const response = await fetch(this.submitUrlValue, {
        method: "POST", signal: this.submission.signal,
        headers: { "Content-Type": "application/json", Accept: "application/json",
                   "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content },
        body: JSON.stringify({ cleanings: slots.map(slot => this.period(slot)) })
      })
      const result = await response.json()
      if (response.ok) {
        this.sent = true
        return Turbo.visit(result.location)
      }

      const failed = slots[result.index]
      if (failed) {
        const cleaner = this.selected(failed)
        this.invalidate(failed)
        if (cleaner) failed.reviewChoice = { id: cleaner.value, name: cleaner.dataset.name }
        this.message(failed, this.label("review_period", "Review this period and search again."))
        this.setPeriodError(failed, result.message)
        this.selectTab(failed.id)
      }
      this.showError(failed ? this.formatLabel("cleaning_error", "Cleaning {index}: {message}", { index: result.index + 1, message: result.message }) : result.message)
    } catch {
      if (!this.submission.signal.aborted) this.showError(this.label("send_error", "Could not send the requests. Please try again."))
    } finally {
      if (!this.sent) {
        this.pending = false
        this.element.querySelector(".sabai-find-comparison").inert = false
        this.bulkFormTarget.inert = false
        this.update()
      }
    }
  }

  setPeriodError(slot, text) {
    const error = slot.summary.querySelector("[data-period-error]")
    error.textContent = text
    error.hidden = !text
  }

  showError(text) {
    this.errorTarget.textContent = text
    this.errorTarget.hidden = false
  }

  label(key, fallback) {
    return this.hasLabelsValue && this.labelsValue[key] ? this.labelsValue[key] : fallback
  }

  formatLabel(key, fallback, values) {
    return Object.entries(values).reduce(
      (text, [name, value]) => text.replaceAll(`{${name}}`, String(value)),
      this.label(key, fallback)
    )
  }
}
