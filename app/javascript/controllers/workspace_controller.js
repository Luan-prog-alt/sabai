import { Controller } from "@hotwired/stimulus"

const scrollPositions = new WeakMap()

export default class extends Controller {
  static targets = ["content"]
  static values = { section: String }

  connect() {
    this.visit()
  }

  visit(event) {
    const anchor = window.location.hash.slice(1)
    const section = this.sectionValue === "overview" && ["requests", "cleanings"].includes(anchor)
      ? anchor
      : this.sectionValue

    this.sidebar.querySelectorAll("[data-workspace-section]").forEach((link) => {
      if (link.dataset.workspaceSection === section) link.setAttribute("aria-current", "page")
      else link.removeAttribute("aria-current")
    })

    this.closeMenu()

    if (event?.type === "turbo:load" || this.restoredVisit !== this.visitId) {
      const position = scrollPositions.get(this.sidebar)?.get(this.visitId)
      if (position !== undefined) this.contentTarget.scrollTop = position
      else if (anchor) document.getElementById(anchor)?.scrollIntoView()
      else this.contentTarget.scrollTop = 0
      this.restoredVisit = this.visitId
    }

    if (event?.detail?.timing?.visitStart && !anchor) this.contentTarget.focus({ preventScroll: true })
  }

  rememberScroll() {
    if (!this.restoredVisit) return

    if (!scrollPositions.has(this.sidebar)) scrollPositions.set(this.sidebar, new Map())
    scrollPositions.get(this.sidebar).set(this.restoredVisit, this.contentTarget.scrollTop)
  }

  toggleMenu(event) {
    const button = event.currentTarget
    button.setAttribute("aria-expanded", button.getAttribute("aria-expanded") !== "true")
  }

  closeMenu(event) {
    const button = this.sidebar.querySelector(".sabai-menu-toggle")
    if (button?.getAttribute("aria-expanded") !== "true") return

    button.setAttribute("aria-expanded", "false")
    if (event?.type === "keydown") button.focus()
  }

  get sidebar() {
    return this.element.querySelector(".sabai-sidebar")
  }

  get visitId() {
    return history.state?.turbo?.restorationIdentifier
  }
}
