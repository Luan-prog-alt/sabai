import { Controller } from "@hotwired/stimulus"

// Mapa público da landing: áreas aproximadas com imóveis (verde) e cleaners (magenta), conforme o perfil
// que o chat sugeriu. O servidor manda só contagens por célula de ~1 km. A posição do visitante, quando
// ele permite, serve só para centralizar o mapa: o Sabai não a recebe nem guarda. Ao centralizar, o
// Mapbox recebe do navegador os pedidos das imagens da região mostrada, como em qualquer movimento do mapa.
// O carregamento do Mapbox e o desenho do pin repetem o property_map_controller, que não os exporta.
const mapboxDirectory = "https://api.mapbox.com/mapbox-gl-js/v3.36.0"
const pinKinds = { host: ["rental", "rentals"], cleaner: ["cleaner", "cleaners"] }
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
  return pin
}

export default class extends Controller {
  static targets = ["canvas", "caption", "locate", "signal"]
  static values = { url: String, token: String, deferUntilReply: Boolean }

  connect() {
    this.markers = []
    this.connected = true
    if (this.hasLocateTarget) this.locateTarget.hidden = !("geolocation" in navigator)
    if (!this.deferUntilReplyValue) this.load()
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
    this.mapReady = false
    if (this.deferUntilReplyValue) delete this.element.dataset.mapState
  }

  // O chat troca este elemento a cada resposta. Quando o perfil sugerido muda, os pins são buscados de novo.
  signalTargetConnected(signal) {
    if (!this.connected || signal.dataset.audience === this.audience) return
    if (this.deferUntilReplyValue &&
        (signal.dataset.contextualReply !== "true" || !Object.hasOwn(pinKinds, signal.dataset.audience))) return

    this.load()
  }

  async load() {
    this.audience = this.hasSignalTarget ? this.signalTarget.dataset.audience : ""
    const request = (this.request = Symbol("pins"))
    if (this.deferUntilReplyValue) {
      this.clearMarkers()
      this.element.dataset.mapState = "loading"
      this.captionTarget.textContent = "Loading demo areas…"
    }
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
    if (this.deferUntilReplyValue) this.element.dataset.mapState = "fallback"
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
      if (this.deferUntilReplyValue) this.element.dataset.mapState = "fallback"
      this.captionTarget.textContent = "No areas to show yet."
      return
    }
    this.canvasTarget.hidden = false
    const initializing = !this.map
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
    const caption = this.deferUntilReplyValue ? "Approximate demo areas." : defaultCaption
    if (!this.located) this.captionTarget.textContent = caption
    if (this.deferUntilReplyValue) {
      if (this.mapReady) this.element.dataset.mapState = "ready"
      if (initializing) {
        this.map.once("load", () => {
          this.mapReady = true
          if (this.bounds) this.element.dataset.mapState = "ready"
        })
        this.map.once("error", () => {
          if (this.mapReady || !this.bounds) return

          this.element.dataset.mapState = "fallback"
          this.captionTarget.textContent = "The map is unavailable right now."
        })
      }
    }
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
        this.captionTarget.textContent = this.deferUntilReplyValue ?
          "Location not shared. Showing demo areas." : "Location not shared. Showing every Sabai area."
      },
      { enableHighAccuracy: false, maximumAge: 600000, timeout: 8000 }
    )
  }
}
