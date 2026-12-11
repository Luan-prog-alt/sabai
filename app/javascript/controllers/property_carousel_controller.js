import { Controller } from "@hotwired/stimulus"

const INTERVAL = 5000

export default class extends Controller {
  static targets = ["slide", "photo", "indicator"]

  connect() {
    this.index = this.slideTargets.findIndex((image) => image.classList.contains("is-current"))
    this.visible = false
    this.hovered = this.element.matches(":hover") && window.matchMedia("(hover: hover)").matches
    this.focused = this.element.contains(document.activeElement)
    this.suspended = false
    this.pending = null
    this.motion = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.motionChanged = () => this.schedule()
    this.motion.addEventListener("change", this.motionChanged)

    this.observer = new IntersectionObserver(([entry]) => {
      this.visible = entry.isIntersecting && entry.intersectionRatio >= 0.25
      this.schedule()
    }, { threshold: 0.25 })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.suspend()
    this.observer.disconnect()
    this.motion.removeEventListener("change", this.motionChanged)
  }

  suspend() {
    this.suspended = true
    this.pending = null
    window.clearTimeout(this.timer)
  }

  enter(event) {
    if (event.pointerType === "touch") return

    this.hovered = true
    this.schedule()
  }

  leave() {
    this.hovered = false
    this.schedule()
  }

  focusIn() {
    this.focused = true
    this.schedule()
  }

  focusOut(event) {
    this.focused = this.element.contains(event.relatedTarget)
    this.schedule()
  }

  previous() {
    const current = this.pending?.index ?? this.index
    this.show((current - 1 + this.slideTargets.length) % this.slideTargets.length)
  }

  next() {
    const current = this.pending?.index ?? this.index
    this.show((current + 1) % this.slideTargets.length)
  }

  select({ params }) {
    this.show(params.index)
  }

  canPlay() {
    return this.photoTargets.length > 1 && this.index < this.photoTargets.length &&
      !this.suspended && this.visible && !this.hovered && !this.focused &&
      !document.hidden && !this.motion.matches &&
      !document.querySelector(".sabai-tour-thumbnail dialog[open]")
  }

  schedule() {
    window.clearTimeout(this.timer)
    if (this.pending || !this.canPlay()) return

    this.timer = window.setTimeout(() => {
      if (this.canPlay()) this.show((this.index + 1) % this.photoTargets.length, true)
    }, INTERVAL)
  }

  async show(index, automatic = false) {
    window.clearTimeout(this.timer)
    const request = { index }
    this.pending = request
    const slide = this.slideTargets[index]

    try {
      if (slide instanceof HTMLImageElement) {
        slide.src ||= slide.dataset.src
        await slide.decode()
      }
      if (this.pending !== request || (automatic && !this.canPlay())) return

      this.slideTargets[this.index].classList.remove("is-current")
      this.slideTargets[this.index].setAttribute("inert", "")
      this.indicatorTargets[this.index].setAttribute("aria-current", "false")
      slide.classList.add("is-current")
      slide.removeAttribute("inert")
      this.indicatorTargets[index].setAttribute("aria-current", "true")
      this.index = index
    } catch {
      // Keep the current photo visible if the requested one cannot load.
    } finally {
      if (this.pending === request) {
        this.pending = null
        this.schedule()
      }
    }
  }
}
