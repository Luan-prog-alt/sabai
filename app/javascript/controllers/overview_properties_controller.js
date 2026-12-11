import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track", "controls", "previous", "next"]

  connect() {
    if (!this.hasControlsTarget) return

    this.resizeObserver = new ResizeObserver(() => this.updateControls())
    this.resizeObserver.observe(this.trackTarget)
    this.updateControls()
  }

  disconnect() {
    this.resizeObserver?.disconnect()
  }

  previous() {
    this.scroll(-1)
  }

  next() {
    this.scroll(1)
  }

  scroll(direction) {
    const track = this.trackTarget
    const gap = parseFloat(getComputedStyle(track).columnGap)
    const step = track.firstElementChild.getBoundingClientRect().width + gap
    track.scrollBy({ left: direction * step })
  }

  updateControls() {
    if (!this.hasControlsTarget) return

    const { clientWidth, scrollWidth, scrollLeft } = this.trackTarget
    const maxScroll = scrollWidth - clientWidth

    this.trackTarget.tabIndex = maxScroll > 1 ? 0 : -1
    this.controlsTarget.hidden = maxScroll <= 1
    this.previousTarget.disabled = scrollLeft <= 1
    this.nextTarget.disabled = maxScroll - scrollLeft <= 1
  }
}
