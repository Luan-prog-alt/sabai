import { Controller } from "@hotwired/stimulus"

// Mapa público da landing: áreas aproximadas com imóveis (verde) e cleaners (magenta), conforme o perfil
// que o chat sugeriu. O servidor manda só contagens por célula de ~1 km. A posição do visitante, quando
// ele permite, serve só para centralizar o mapa: o Sabai não a recebe nem guarda. Ao centralizar, o
// Mapbox recebe do navegador os pedidos das imagens da região mostrada, como em qualquer movimento do mapa.
// O carregamento do Mapbox e o desenho do pin repetem o property_map_controller, que não os exporta.
const mapboxDirectory = "https://api.mapbox.com/mapbox-gl-js/v3.36.0"
const pinKinds = { host: ["rental", "rentals"], cleaner: ["cleaner", "cleaners"] }
const logoPaths = [
  "M24 34C12 26 14 16 24 4c10 12 12 22 0 30Z",
  "M24 34C12 35 6 26 7 11c4 1 8 3 11 6m6 17c12 1 18-8 17-23-4 1-8 3-11 6",
  "M24 34C13 40 4 33 1 23c3-1 6-1 9 0m14 11c11 6 20-1 23-11-3-1-6-1-9 0"
]
const svgNamespace = "http://www.w3.org/2000/svg"
const defaultCaption = "Approximate areas where Sabai has rentals and cleaners."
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

function validPin(pin) {
  return Object.hasOwn(pinKinds, pin?.kind) && Number.isInteger(pin.count) && pin.count > 0 &&
    Array.isArray(pin.coordinates) && pin.coordinates.length === 2 && pin.coordinates.every(Number.isFinite)
}

function pinElement(kind, count) {
  const label = `${count} ${pinKinds[kind][count === 1 ? 0 : 1]} around here`
  const pin = document.createElement("div")
  pin.className = `sabai-map-pin sabai-map-pin-${kind}`
  pin.title = label
  pin.setAttribute("role", "img")
  pin.setAttribute("aria-label", label)
  const logo = document.createElementNS(svgNamespace, "svg")
  logo.setAttribute("viewBox", "0 0 48 40")
  logo.setAttribute("aria-hidden", "true")
  logoPaths.forEach((shape) => {
    const path = document.createElementNS(svgNamespace, "path")
    path.setAttribute("d", shape)
    logo.append(path)
  })
  pin.append(logo)
  return pin
}

export default class extends Controller {
  static targets = ["canvas", "caption", "locate", "signal"]
  static values = { url: String, token: String }

  connect() {
    this.markers = []
    this.connected = true
    if (this.hasLocateTarget) this.locateTarget.hidden = !("geolocation" in navigator)
    this.load()
  }

  disconnect() {
    this.connected = false
    this.map?.remove()
    this.map = undefined
    this.markers = []
    this.bounds = undefined
    this.located = false
    this.request = undefined
    this.audience = undefined
  }

  // O chat troca este elemento a cada resposta. Quando o perfil sugerido muda, os pins são buscados de novo.
  signalTargetConnected(signal) {
    if (!this.connected || signal.dataset.audience === this.audience) return

    this.load()
  }

  async load() {
    this.audience = this.hasSignalTarget ? this.signalTarget.dataset.audience : ""
    const request = (this.request = Symbol("pins"))
    try {
      const [mapbox, response] = await Promise.all([
        loadMapbox(),
        fetch(this.urlValue, { headers: { Accept: "application/json" }, credentials: "same-origin" })
      ])
      if (!response.ok) throw new Error("pins unavailable")
      const result = await response.json()
      if (this.request !== request || !this.connected) return

      this.draw(mapbox, Array.isArray(result.pins) ? result.pins.filter(validPin) : [])
    } catch {
      if (this.request === request) this.unavailable()
    }
  }

  // Sem pins do perfil antigo na tela, e a próxima troca do sinal tenta buscar de novo.
  unavailable() {
    this.clearMarkers()
    this.audience = undefined
    this.captionTarget.textContent = "The map is unavailable right now."
  }

  clearMarkers() {
    this.markers.forEach((marker) => marker.remove())
    this.markers = []
    this.bounds = undefined
  }

  draw(mapbox, pins) {
    this.clearMarkers()
    if (!pins.length) {
      this.captionTarget.textContent = "No areas to show yet."
      return
    }
    this.canvasTarget.hidden = false
    this.map ||= new mapbox.Map({
      accessToken: this.tokenValue,
      container: this.canvasTarget,
      style: "mapbox://styles/mapbox/streets-v12",
      center: pins[0].coordinates,
      zoom: 10,
      // O mapa se move sem prender a rolagem da página: dois dedos ou ctrl + roda.
      cooperativeGestures: true
    })
    const bounds = new mapbox.LngLatBounds(pins[0].coordinates, pins[0].coordinates)
    this.markers = pins.map((pin) => {
      bounds.extend(pin.coordinates)
      return new mapbox.Marker({ element: pinElement(pin.kind, pin.count) }).setLngLat(pin.coordinates).addTo(this.map)
    })
    this.bounds = bounds
    // Quem já centralizou na própria posição continua nela quando os pins mudam.
    if (!this.located) this.showAll()
    this.captionTarget.textContent = this.located ? this.captionTarget.textContent : defaultCaption
  }

  // A visão padrão: todas as áreas da plataforma.
  showAll() {
    if (!this.bounds) return

    this.map?.fitBounds(this.bounds, { padding: { top: 32, right: 32, bottom: 110, left: 32 }, maxZoom: 13, animate: false })
  }

  // Só com o clique da pessoa. A posição não é enviada ao Sabai nem guardada.
  locate() {
    if (!this.map || !("geolocation" in navigator)) return

    const button = this.locateTarget
    button.disabled = true
    navigator.geolocation.getCurrentPosition(
      ({ coords }) => {
        button.disabled = false
        if (!this.map) return
        this.located = true
        this.map.flyTo({ center: [coords.longitude, coords.latitude], zoom: 12 })
        this.captionTarget.textContent = "Centered near you. Sabai does not receive or store your location."
      },
      () => {
        button.disabled = false
        this.located = false
        this.showAll()
        this.captionTarget.textContent = "Location not shared. Showing every Sabai area."
      },
      { enableHighAccuracy: false, maximumAge: 600000, timeout: 8000 }
    )
  }
}
