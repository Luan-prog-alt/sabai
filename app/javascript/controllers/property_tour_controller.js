import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "embed", "viewer"]

  open() {
    if (this.dialogTarget.open) return

    this.dialogTarget.showModal()
    this.dispatch("visibility", { target: document })
    const frame = document.createElement("iframe")
    frame.title = "360° virtual tour"
    frame.allow = "autoplay; fullscreen; gyroscope; accelerometer"
    frame.allowFullscreen = true
    frame.setAttribute("sandbox", "allow-scripts allow-same-origin")
    frame.srcdoc = `<!doctype html><html lang="en"><body>${this.embedTarget.innerHTML}</body></html>`
    this.viewerTarget.replaceChildren(frame)
  }

  close() {
    this.dialogTarget.close()
    this.unload()
  }

  unload() {
    if (this.dialogTarget.open || !this.hasViewerTarget || !this.viewerTarget.firstChild) return

    this.viewerTarget.replaceChildren()
    this.dispatch("visibility", { target: document })
  }

  disconnect() {
    if (this.hasDialogTarget) this.close()
  }
}
