import { Controller } from "@hotwired/stimulus"

const mapboxDirectory = "https://api.mapbox.com/mapbox-gl-js/v3.36.0"
let mapboxAssets

function loadMapbox() {
  if (mapboxAssets) return mapboxAssets

  const stylesheet = document.createElement("link")
  stylesheet.rel = "stylesheet"
  stylesheet.href = mapboxDirectory + "/mapbox-gl.css"

  const script = document.createElement("script")
  script.src = mapboxDirectory + "/mapbox-gl.js"

  mapboxAssets = Promise.all([stylesheet, script].map((asset) => new Promise((resolve, reject) => {
    asset.addEventListener("load", resolve, { once: true })
    asset.addEventListener("error", reject, { once: true })
    document.head.append(asset)
  }))).then(() => window.mapboxgl).catch((error) => {
    stylesheet.remove()
    script.remove()
    mapboxAssets = undefined
    throw error
  })
  return mapboxAssets
}

export default class extends Controller {
  static targets = ["canvas", "caption"]
  static values = { url: String, token: String }

  connect() {
    this.neighborhood = this.captionTarget.textContent.trim()
    this.loadLocation()
  }

  disconnect() {
    this.reset()
  }

  async loadLocation() {
    this.request = new AbortController()
    const { signal } = this.request

    try {
      const response = await fetch(this.urlValue, { signal, cache: "no-store" })
      if (!response.ok) return

      const { coordinates, precision } = await response.json()
      if (!coordinates) return

      const mapbox = await loadMapbox()
      if (signal.aborted || !mapbox?.supported()) return

      this.draw(mapbox, coordinates, precision)
    } catch {
      if (!signal.aborted) this.reset()
    }
  }

  draw(mapbox, coordinates, precision) {
    const exact = precision === "exact"
    this.canvasTarget.hidden = false
    this.map = new mapbox.Map({
      accessToken: this.tokenValue,
      container: this.canvasTarget,
      style: "mapbox://styles/mapbox/streets-v12",
      center: coordinates,
      zoom: exact ? 16 : 12,
      interactive: false
    })
    this.map.once("error", () => this.reset())
    this.map.once("load", () => {
      this.captionTarget.textContent = exact ? "Property location" : "Approximate area"
      if (exact) {
        new mapbox.Marker({ color: "#124d35" }).setLngLat(coordinates).addTo(this.map)
      } else if (precision === "approximate") {
        this.drawApproximateArea(coordinates)
      }
    })
  }

  drawApproximateArea(coordinates) {
    const green = getComputedStyle(this.element).getPropertyValue("--sabai-forest").trim()
    this.map.addSource("approximate-area", {
      type: "geojson",
      data: { type: "Point", coordinates }
    })
    this.map.addLayer({
      id: "approximate-area",
      type: "circle",
      source: "approximate-area",
      paint: {
        "circle-radius": 36,
        "circle-color": green,
        "circle-opacity": 0.24,
        "circle-stroke-color": green,
        "circle-stroke-width": 2
      }
    })
  }

  reset() {
    this.request?.abort()
    this.map?.remove()
    this.map = undefined
    if (this.hasCanvasTarget) this.canvasTarget.hidden = true
    if (this.hasCaptionTarget) this.captionTarget.textContent = this.neighborhood
  }
}
