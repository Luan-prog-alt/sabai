import { Controller } from "@hotwired/stimulus"

const mapboxDirectory = "https://api.mapbox.com/mapbox-gl-js/v3.36.0"
const captions = {
  exact: "Exact property location",
  approximate_neighborhood: "Approximate neighborhood",
  approximate_city: "Approximate city"
}
const addressFields = ["country_code", "state", "city", "neighborhood", "street", "street_number", "postal_code"]
const previewDelay = 800
const pinKinds = ["host", "cleaner"]
const numberedPinKinds = ["appointment", "opportunity"]

function validPoint(coordinates) {
  return Array.isArray(coordinates) && coordinates.length === 2 && coordinates.every(Number.isFinite)
}

// Pins por tipo: verde para o imóvel do host, magenta para o cleaner (cores no CSS).
function pinElement(kind, label, number) {
  const pin = document.createElement("div")
  pin.className = `sabai-map-pin sabai-map-pin-${kind}`
  if (number) {
    pin.className += " sabai-map-pin-numbered"
    pin.textContent = String(number)
  }
  if (label) {
    pin.title = label
    pin.setAttribute("role", "img")
    pin.setAttribute("aria-label", label)
  }
  return pin
}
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
  static values = { url: String, token: String, preview: Boolean, initialLocation: Object, labels: Object, unavailableCaption: String }

  connect() {
    this.neighborhood = this.captionTarget.textContent.trim()
    if (!this.previewValue) return this.loadLocation({}, this.hasInitialLocationValue && this.initialLocationValue)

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
    return this.loadLocation({}, this.hasInitialLocationValue && this.initialLocationValue)
  }

  previewLocation() {
    const address = this.formAddress()
    const key = this.addressKey(address)
    if (this.previewAddress === key) return

    this.reset()
    this.observedAddress = key
    const existing = this.initialLocation(key)
    if (!existing && !this.completeAddress(address)) {
      this.captionTarget.textContent = this.label("complete_before_preview", "Complete the address before previewing the location.")
      return
    }

    this.previewAddress = key
    this.captionTarget.textContent = this.label("looking_up", "Looking up the location…")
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

      this.overlay = this.pinsOverlay(result)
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
      this.captionTarget.textContent = this.label("preview_unavailable", "Map preview is unavailable. You can still save the address.")
      if (this.hasRetryTarget) this.retryTarget.hidden = false
    }
    if (this.hasUnavailableCaptionValue) this.captionTarget.textContent = this.unavailableCaptionValue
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
      interactive: Boolean(this.overlay),
      // Com pins o mapa se move, mas sem prender a rolagem da página: dois dedos ou ctrl + roda.
      cooperativeGestures: Boolean(this.overlay)
    })
    this.map = map
    map.once("error", () => {
      if (this.map === map && !this.stalePreview()) this.mapUnavailable()
    })
    map.once("load", () => {
      if (this.map !== map || this.stalePreview()) return
      this.setLoading(false)
      if (this.previewValue || !this.hasInitialLocationValue) {
        this.captionTarget.textContent = this.label(precision, captions[precision])
      }
      if (this.overlay) {
        this.drawPins(mapbox, coordinates)
      } else if (exact) {
        const color = getComputedStyle(this.element).getPropertyValue("--sabai-forest").trim() || "#064e3b"
        const marker = new mapbox.Marker({ color }).setLngLat(coordinates).addTo(this.map)
        const element = marker.getElement()
        const exactLabel = this.label("exact", captions.exact)
        element.title = exactLabel
        element.setAttribute("role", "img")
        element.setAttribute("aria-label", exactLabel)
      } else {
        this.drawApproximateArea(coordinates)
      }
    })
  }

  // Só existe quando a resposta traz a lista de pins. Pin fora do formato esperado é ignorado.
  pinsOverlay(result) {
    if (!Array.isArray(result.pins)) return undefined

    return {
      marker: pinKinds.includes(result.marker) ? result.marker : undefined,
      pins: result.pins.filter((pin) => validPoint(pin?.coordinates) && (pinKinds.includes(pin.kind) ||
        (numberedPinKinds.includes(pin.kind) && Number.isSafeInteger(pin.number) && pin.number > 0)))
    }
  }

  drawPins(mapbox, center) {
    const { marker, pins } = this.overlay
    const bounds = new mapbox.LngLatBounds(center, center)
    const positions = new Map()
    pins.forEach((pin) => {
      const label = typeof pin.label === "string" ? pin.label : ""
      const number = numberedPinKinds.includes(pin.kind) ? pin.number : undefined
      const offset = number ? this.numberedPinOffset(positions, pin.coordinates) : undefined
      this.addPin(mapbox, pin.kind, pin.coordinates, label, number, offset)
      bounds.extend(pin.coordinates)
    })
    // Por último, para o pin de quem está olhando ficar por cima dos outros.
    if (marker) {
      const markerLabel = marker === "host"
        ? this.label("your_property", "Your property")
        : this.label("your_area", "Your area")
      this.addPin(mapbox, marker, center, markerLabel)
    }
    // Mais espaço embaixo: a legenda e a faixa do bairro ficam por cima do mapa.
    const sidePadding = positions.size ? 56 : 32
    const padding = { top: 32, right: sidePadding, bottom: 110, left: sidePadding }
    if (!pins.length) return

    const map = this.map
    const fit = () => map.fitBounds(bounds, { padding, maxZoom: 14, animate: false })
    if (positions.size && typeof ResizeObserver === "function") {
      this.resizeObserver = new ResizeObserver(() => {
        if (this.map !== map || !this.canvasTarget.clientWidth) return
        map.resize()
        fit()
      })
      this.resizeObserver.observe(this.canvasTarget)
    } else {
      fit()
    }
  }

  numberedPinOffset(positions, coordinates) {
    const key = coordinates.join(",")
    const index = positions.get(key) || 0
    positions.set(key, index + 1)
    const column = [0, 1, -1][index % 3]
    return [column * 34, Math.floor(index / 3) * 34]
  }

  addPin(mapbox, kind, coordinates, label, number, offset) {
    new mapbox.Marker({ element: pinElement(kind, label, number), offset }).setLngLat(coordinates).addTo(this.map)
  }

  drawApproximateArea(coordinates) {
    const green = getComputedStyle(this.element).getPropertyValue("--sabai-forest").trim() || "#064e3b"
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
        "circle-opacity": 0.18,
        "circle-stroke-color": green,
        "circle-stroke-opacity": 0.65,
        "circle-stroke-width": 1.5
      }
    })
  }

  reset() {
    clearTimeout(this.previewTimer)
    this.request?.abort()
    this.previewAddress = undefined
    this.overlay = undefined
    this.resizeObserver?.disconnect()
    this.resizeObserver = undefined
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

  label(key, fallback) {
    return this.hasLabelsValue && this.labelsValue[key] ? this.labelsValue[key] : fallback
  }
}
