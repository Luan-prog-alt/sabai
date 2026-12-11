import { Controller } from "@hotwired/stimulus"

const mapboxDirectory = "https://api.mapbox.com/mapbox-gl-js/v3.36.0"
const captions = {
  exact: "Exact property location",
  approximate_neighborhood: "Approximate neighborhood",
  approximate_city: "Approximate city"
}
const addressFields = ["country_code", "state", "city", "neighborhood", "street", "street_number", "postal_code"]
const previewDelay = 800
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
  static targets = ["canvas", "caption", "retry", "loading"]
  static values = { url: String, token: String, preview: Boolean, initialLocation: Object }

  connect() {
    this.neighborhood = this.captionTarget.textContent.trim()
    if (!this.previewValue) return this.loadLocation()

    this.initialAddress = this.addressKey(this.formAddress())
    this.observedAddress = undefined
    this.schedulePreview()
  }

  disconnect() {
    this.reloadAfterRender = false
    this.reset()
  }

  beforeRender() {
    // A Turbo morph can retain this controller even though booking access changed.
    this.reloadAfterRender = true
    this.reset()
  }

  afterRender() {
    if (!this.reloadAfterRender || !this.element.isConnected) return

    this.reloadAfterRender = false
    return this.loadLocation()
  }

  previewLocation() {
    const address = this.formAddress()
    const key = this.addressKey(address)
    if (this.previewAddress === key) return

    this.reset()
    this.observedAddress = key
    const existing = this.initialLocation(key)
    if (!existing && !this.completeAddress(address)) {
      this.captionTarget.textContent = "Complete the address before previewing the location."
      return
    }

    this.previewAddress = key
    this.captionTarget.textContent = "Looking up the location…"
    this.setLoading(true)
    if (existing) return this.loadLocation({}, existing)

    return this.loadLocation({
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || ""
      },
      body: JSON.stringify({ property: address })
    })
  }

  formAddress() {
    const form = this.element.closest("form")
    return Object.fromEntries(addressFields.map((field) => [field, form.elements.namedItem(`property[${field}]`).value.trim()]))
  }

  addressChanged(event) {
    if (event.target.form === this.element.closest("form")) this.schedulePreview()
  }

  schedulePreview() {
    const address = this.formAddress()
    const key = this.addressKey(address)
    if (key === this.observedAddress) return

    this.reset()
    this.observedAddress = key
    if (this.initialLocation(key)) return this.previewLocation()
    if (!this.completeAddress(address)) return

    this.previewTimer = setTimeout(() => this.previewLocation(), previewDelay)
  }

  addressKey(address) {
    const postal_code = address.country_code === "BR" ? address.postal_code.replace(/-/g, "") : address.postal_code
    return JSON.stringify({ ...address, postal_code })
  }

  completeAddress(address) {
    return Object.values(address).every(Boolean) &&
      (address.country_code !== "BR" || /^[0-9]{5}-?[0-9]{3}$/.test(address.postal_code))
  }

  initialLocation(key) {
    return this.hasInitialLocationValue && key === this.initialAddress ? this.initialLocationValue : undefined
  }

  async fetchLocation(options, signal) {
    const response = await fetch(this.urlValue, { ...options, signal, cache: "no-store" })
    return response.ok ? response.json() : {}
  }

  async loadLocation(options = {}, existing) {
    this.request = new AbortController()
    const { signal } = this.request

    try {
      const result = existing || await this.fetchLocation(options, signal)
      if (signal.aborted || this.stalePreview()) return
      if (!result.coordinates) return this.mapUnavailable()

      const mapbox = await loadMapbox()
      if (signal.aborted || this.stalePreview()) return
      if (!mapbox?.supported()) return this.mapUnavailable()

      this.draw(mapbox, result.coordinates, result.precision)
    } catch {
      if (!signal.aborted && !this.stalePreview()) this.mapUnavailable()
    }
  }

  stalePreview() {
    if (!this.previewValue || this.addressKey(this.formAddress()) === this.previewAddress) return false

    this.schedulePreview()
    return true
  }

  mapUnavailable() {
    this.reset()
    if (this.previewValue) {
      this.captionTarget.textContent = "Map preview is unavailable. You can still save the address."
      if (this.hasRetryTarget) this.retryTarget.hidden = false
    }
  }

  draw(mapbox, coordinates, precision) {
    if (!Object.hasOwn(captions, precision)) return this.mapUnavailable()

    const exact = precision === "exact"
    this.canvasTarget.hidden = false
    const map = new mapbox.Map({
      accessToken: this.tokenValue,
      container: this.canvasTarget,
      style: "mapbox://styles/mapbox/streets-v12",
      center: coordinates,
      zoom: { exact: 16, approximate_neighborhood: 12, approximate_city: 10 }[precision],
      interactive: false
    })
    this.map = map
    map.once("error", () => {
      if (this.map === map && !this.stalePreview()) this.mapUnavailable()
    })
    map.once("load", () => {
      if (this.map !== map || this.stalePreview()) return
      this.setLoading(false)
      this.captionTarget.textContent = captions[precision]
      if (exact) {
        new mapbox.Marker({ color: "#124d35" }).setLngLat(coordinates).addTo(this.map)
      } else {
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
    clearTimeout(this.previewTimer)
    this.request?.abort()
    this.previewAddress = undefined
    const map = this.map
    this.map = undefined
    map?.remove()
    if (this.hasCanvasTarget) this.canvasTarget.hidden = true
    if (this.hasCaptionTarget) this.captionTarget.textContent = this.neighborhood
    if (this.hasRetryTarget) this.retryTarget.hidden = true
    this.setLoading(false)
  }

  setLoading(loading) {
    if (this.hasLoadingTarget) this.loadingTarget.hidden = !loading
  }
}
