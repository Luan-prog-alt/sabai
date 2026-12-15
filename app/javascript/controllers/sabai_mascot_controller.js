import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["iris", "lid", "shine"]
  static values = { faces: Object }

  setState(event) {
    if (event.target !== this.element) return

    const { state } = event.detail ?? {}
    const faces = this.facesValue
    if (!Object.hasOwn(faces, state) || state === this.element.dataset.sabaiMascotState) return

    const { lid, iris, shine: [x, y] } = faces[state]
    const opacity = iris ? "1" : "0"
    this.lidTarget.setAttribute("d", lid)
    this.lidTarget.setAttribute("stroke-width", iris ? "10" : "17")
    // V4 fades the previous iris out in place as the lid closes.
    if (iris) this.irisTarget.setAttribute("d", iris)
    this.irisTarget.setAttribute("opacity", opacity)
    this.shineTarget.setAttribute("opacity", opacity)
    this.shineTarget.style.transform = `translate(${x}px, ${y}px)`

    this.element.dataset.sabaiMascotState = state
  }
}
