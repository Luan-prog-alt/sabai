import { Controller } from "@hotwired/stimulus"

const scrollPositions = new WeakMap()

export default class extends Controller {
  static targets = ["content", "sidebar"]
  static values = { section: String }

  connect() {
    this.connected = true
    this.visit()
  }

  disconnect() {
    this.connected = false
  }

  sidebarTargetConnected() {
    if (this.connected) this.visit()
  }

  contentTargetConnected() {
    if (this.connected) this.visit()
  }

  visit(event) {
    const sidebar = this.sidebar
    if (!sidebar || !this.hasContentTarget) return

    const anchor = window.location.hash.slice(1)
    const section = this.sectionValue === "overview" && ["requests", "cleanings"].includes(anchor)
      ? anchor
      : this.sectionValue

    sidebar.querySelectorAll("[data-workspace-section]").forEach((link) => {
      if (link.dataset.workspaceSection === section) link.setAttribute("aria-current", "page")
      else link.removeAttribute("aria-current")
    })

    this.closeMenu()

    if (event?.type === "turbo:load" || this.restoredVisit !== this.visitId) {
      const position = scrollPositions.get(sidebar)?.get(this.visitId)
      if (position !== undefined) this.contentTarget.scrollTop = position
      else if (anchor) document.getElementById(anchor)?.scrollIntoView()
      else this.contentTarget.scrollTop = 0
      this.restoredVisit = this.visitId
    }

    if (event?.detail?.timing?.visitStart && !anchor) this.contentTarget.focus({ preventScroll: true })
  }

  rememberScroll() {
    const sidebar = this.sidebar
    if (!sidebar || !this.hasContentTarget || !this.restoredVisit) return

    if (!scrollPositions.has(sidebar)) scrollPositions.set(sidebar, new Map())
    scrollPositions.get(sidebar).set(this.restoredVisit, this.contentTarget.scrollTop)
  }

  toggleMenu(event) {
    const button = event.currentTarget
    button.setAttribute("aria-expanded", button.getAttribute("aria-expanded") !== "true")
  }

  closeMenu(event) {
    const button = this.sidebar?.querySelector(".sabai-menu-toggle")
    if (button?.getAttribute("aria-expanded") !== "true") return

    button.setAttribute("aria-expanded", "false")
    if (event?.type === "keydown") button.focus()
  }

  get sidebar() {
    return this.connected && this.element.isConnected && this.hasSidebarTarget ? this.sidebarTarget : null
  }

  get visitId() {
    return history.state?.turbo?.restorationIdentifier
  }
}
