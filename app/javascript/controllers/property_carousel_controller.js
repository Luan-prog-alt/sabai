import { Controller } from "@hotwired/stimulus"

const INTERVAL = 5000

export default class extends Controller {
  static targets = ["image", "indicator"]

  connect() {
    this.index = this.imageTargets.findIndex((image) => image.classList.contains("is-current"))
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
    this.show((current - 1 + this.imageTargets.length) % this.imageTargets.length)
  }

  next() {
    const current = this.pending?.index ?? this.index
    this.show((current + 1) % this.imageTargets.length)
  }

  select({ params }) {
    this.show(params.index)
  }

  canPlay() {
    return !this.suspended && this.visible && !this.hovered && !this.focused &&
      !document.hidden && !this.motion.matches &&
      !document.querySelector(".sabai-tour-thumbnail dialog[open]")
  }

  schedule() {
    window.clearTimeout(this.timer)
    if (this.pending || !this.canPlay()) return

    this.timer = window.setTimeout(() => {
      if (this.canPlay()) this.show((this.index + 1) % this.imageTargets.length, true)
    }, INTERVAL)
  }

  async show(index, automatic = false) {
    window.clearTimeout(this.timer)
    const request = { index }
    this.pending = request
    const image = this.imageTargets[index]
    image.src ||= image.dataset.src

    try {
      await image.decode()
      if (this.pending !== request || (automatic && !this.canPlay())) return

      this.imageTargets[this.index].classList.remove("is-current")
      this.indicatorTargets[this.index].setAttribute("aria-current", "false")
      image.classList.add("is-current")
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
