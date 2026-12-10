import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list"]

  connect() {
    this.urls = []
  }

  render({ target }) {
    this.clear()

    for (const file of target.files) {
      const url = URL.createObjectURL(file)
      this.urls.push(url)

      const item = document.createElement("div")
      item.className = "col"
      const thumbnail = document.createElement("div")
      thumbnail.className = "ratio ratio-16x9 overflow-hidden rounded-4"
      const image = document.createElement("img")
      image.src = url
      image.alt = file.name
      image.className = "object-fit-cover"
      thumbnail.append(image)
      item.append(thumbnail)
      this.listTarget.append(item)
    }
  }

  clear() {
    this.urls.forEach((url) => URL.revokeObjectURL(url))
    this.urls = []
    if (this.hasListTarget) this.listTarget.replaceChildren()
  }

  disconnect() {
    this.clear()
  }
}
