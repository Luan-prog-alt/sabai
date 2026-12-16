import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/property_map_controller.js", import.meta.url), "utf8")
const { default: PropertyMapController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function preview(t, options = {}) {
  const fields = {
    country_code: "BR", state: "RJ", city: "Saquarema", postal_code: "28990-000",
    neighborhood: "Centro", street: "Rua de Teste", street_number: "42",
    address_complement: "Private Unit", access_instructions: "Private code", name: "Private name"
  }
  const form = { elements: { namedItem: (name) => ({ value: fields[name.slice(9, -1)] }) } }
  const controller = new PropertyMapController()
  Object.assign(controller, {
    previewValue: true, urlValue: "/host/properties/location_preview.json",
    element: { closest: () => form }, captionTarget: { textContent: "Preview the location before saving." },
    canvasTarget: { hidden: true }, hasCaptionTarget: true, hasCanvasTarget: true,
    hasRetryTarget: true, retryTarget: { hidden: true },
    hasLoadingTarget: true, loadingTarget: { hidden: true }, ...options
  })

  const originalDocument = globalThis.document
  globalThis.document = { querySelector: () => ({ content: "test-csrf-token" }) }
  t.after(() => {
    controller.disconnect()
    globalThis.document = originalDocument
  })

  controller.connect()
  return { controller, fields, form }
}

test("preview requires address fields and sends only geocoding fields in a CSRF-protected POST", async (t) => {
  const fetchMock = t.mock.method(globalThis, "fetch", async (_url, options) => {
    assert.equal(options.method, "POST")
    assert.equal(options.cache, "no-store")
    assert.equal(options.headers["X-CSRF-Token"], "test-csrf-token")
    assert.deepEqual(JSON.parse(options.body), {
      property: {
        country_code: "BR", state: "RJ", city: "Saquarema", postal_code: "28990-000",
        neighborhood: "Centro", street: "Rua de Teste", street_number: "42"
      }
    })
    return { ok: true, json: async () => ({}) }
  }).mock
  const { controller, fields } = preview(t)

  assert.equal(fetchMock.callCount(), 0)
  fields.street_number = ""
  await controller.previewLocation()
  assert.equal(fetchMock.callCount(), 0)
  assert.match(controller.captionTarget.textContent, /Complete the address/)

  fields.street_number = "42"
  await controller.previewLocation()
  assert.equal(fetchMock.callCount(), 1)
  assert.match(controller.captionTarget.textContent, /still save/)
  assert.equal(controller.retryTarget.hidden, false)
  assert.equal(controller.loadingTarget.hidden, true)
})

test("editing the address aborts a preview and discards its late response", async (t) => {
  let finish
  t.mock.method(globalThis, "fetch", () => new Promise((resolve) => { finish = resolve }))
  const { controller, fields, form } = preview(t)
  const pending = controller.previewLocation()
  const { signal } = controller.request
  assert.match(controller.captionTarget.textContent, /Looking up/)

  fields.city = "Maricá"
  controller.addressChanged({ target: { form } })
  assert.equal(signal.aborted, true)

  finish({ ok: true, json: async () => ({ precision: "exact", coordinates: [-42, -22] }) })
  await pending
  assert.equal(controller.canvasTarget.hidden, true)
  assert.equal(controller.captionTarget.textContent, "Preview the location before saving.")
})


test("city and neighborhood use distinct captions and city has a wider zoom", (t) => {
  const { controller } = preview(t)
  controller.previewAddress = controller.addressKey(controller.formAddress())
  const options = []
  const mapbox = { Map: class {
    constructor(settings) { options.push(settings); this.events = {} }
    once(event, callback) { this.events[event] = callback }
    remove() {}
  } }
  const area = t.mock.method(controller, "drawApproximateArea", () => {})
  controller.draw(mapbox, [-42, -22], "approximate_city")
  controller.map.events.load()
  assert.equal(controller.captionTarget.textContent, "Approximate city")

  controller.draw(mapbox, [-42, -22], "approximate_neighborhood")
  controller.map.events.load()
  assert.equal(controller.captionTarget.textContent, "Approximate neighborhood")
  assert.ok(options[0].zoom < options[1].zoom)
  assert.equal(area.mock.callCount(), 2)
})

test("exact property locations use an accessible green Mapbox drop pin", (t) => {
  const { controller } = preview(t)
  controller.previewAddress = controller.addressKey(controller.formAddress())
  const originalGetComputedStyle = globalThis.getComputedStyle
  globalThis.getComputedStyle = () => ({ getPropertyValue: () => "#064e3b" })
  t.after(() => { globalThis.getComputedStyle = originalGetComputedStyle })

  const element = { attributes: {}, setAttribute(name, value) { this.attributes[name] = value } }
  let markerOptions
  const mapbox = {
    Map: class {
      constructor(settings) { this.events = {}; this.settings = settings }
      once(event, callback) { this.events[event] = callback }
      remove() {}
    },
    Marker: class {
      constructor(options) { markerOptions = options }
      setLngLat(coordinates) { this.coordinates = coordinates; return this }
      addTo() { return this }
      getElement() { return element }
    }
  }

  controller.draw(mapbox, [-42, -22], "exact")
  controller.map.events.load()

  assert.deepEqual(markerOptions, { color: "#064e3b" })
  assert.equal(element.title, "Exact property location")
  assert.equal(element.attributes.role, "img")
  assert.equal(element.attributes["aria-label"], "Exact property location")
})

test("approximate areas use a translucent neighborhood-sized visual halo", (t) => {
  const { controller } = preview(t)
  const originalGetComputedStyle = globalThis.getComputedStyle
  globalThis.getComputedStyle = () => ({ getPropertyValue: () => "#064e3b" })
  t.after(() => { globalThis.getComputedStyle = originalGetComputedStyle })
  const sources = []
  const layers = []
  controller.map = {
    addSource: (...arguments_) => sources.push(arguments_),
    addLayer: (layer) => layers.push(layer),
    remove() {}
  }

  controller.drawApproximateArea([-42, -22])

  assert.deepEqual(sources[0], ["approximate-area", { type: "geojson", data: { type: "Point", coordinates: [-42, -22] } }])
  assert.equal(layers[0].paint["circle-radius"], 36)
  assert.equal(layers[0].paint["circle-opacity"], 0.18)
  assert.equal(layers[0].paint["circle-stroke-width"], 1.5)
  assert.equal(layers[0].paint["circle-stroke-opacity"], 0.65)
})

test("automatically previews complete addresses after 800ms without repeating an unchanged lookup", async (t) => {
  const callbacks = new Map()
  let nextId = 0
  t.mock.method(globalThis, "setTimeout", (callback, delay) => {
    assert.equal(delay, 800)
    callbacks.set(++nextId, callback)
    return nextId
  })
  t.mock.method(globalThis, "clearTimeout", id => callbacks.delete(id))
  const { controller, fields, form } = preview(t)
  const fetch = t.mock.method(globalThis, "fetch", async () => ({ ok: false }))

  fields.street = "Rua Nova"
  controller.addressChanged({ target: { form } })
  fields.postal_code = "28990000"
  controller.addressChanged({ target: { form } })
  fields.address_complement = "Apto 1"
  controller.addressChanged({ target: { form } })
  assert.equal(callbacks.size, 1)
  assert.equal(nextId, 2)
  assert.equal(fetch.mock.callCount(), 0)

  await callbacks.get(nextId)()
  controller.addressChanged({ target: { form } })
  assert.equal(callbacks.size, 0)
  assert.equal(fetch.mock.callCount(), 1)
  await controller.previewLocation()
  assert.equal(fetch.mock.callCount(), 2)
})

test("an existing neighborhood point renders without a geocoding request", async (t) => {
  const existing = { coordinates: [-42, -22], precision: "approximate_neighborhood" }
  const fetch = t.mock.method(globalThis, "fetch")
  const load = t.mock.fn(async () => {})
  preview(t, { hasInitialLocationValue: true, initialLocationValue: existing, loadLocation: load })
  assert.equal(fetch.mock.callCount(), 0)
  assert.deepEqual(load.mock.calls[0].arguments, [{}, existing])
})

function bookingMap() {
  const controller = new PropertyMapController()
  Object.assign(controller, {
    previewValue: false, urlValue: "/cleaner/bookings/42.json", element: { isConnected: true },
    canvasTarget: { hidden: false }, hasCanvasTarget: true,
    captionTarget: { textContent: "Exact property location" }, hasCaptionTarget: true,
    neighborhood: "Centro"
  })
  return controller
}

test("Turbo clears an exact map and retries the authorized endpoint on the retained controller", async (t) => {
  const controller = bookingMap()
  const oldMap = { remove: t.mock.fn() }
  controller.map = oldMap
  controller.request = new AbortController()
  const oldRequest = controller.request
  const approximate = { precision: "approximate_neighborhood", coordinates: [-42, -22] }
  const fetch = t.mock.method(globalThis, "fetch", async (url, options) => {
    assert.equal(url, controller.urlValue)
    assert.equal(options.cache, "no-store")
    return { ok: true, json: async () => approximate }
  })
  const originalWindow = globalThis.window
  const originalDocument = globalThis.document
  globalThis.window = { mapboxgl: { supported: () => true } }
  globalThis.document = {
    createElement: () => ({
      addEventListener(type, callback) { if (type === "load") this.loaded = callback }
    }),
    head: { append: (asset) => asset.loaded() }
  }
  t.after(() => { globalThis.window = originalWindow; globalThis.document = originalDocument })
  const draw = t.mock.method(controller, "draw", () => {})

  controller.beforeRender()
  assert.equal(oldRequest.signal.aborted, true)
  assert.equal(oldMap.remove.mock.callCount(), 1)
  assert.equal(controller.canvasTarget.hidden, true)
  assert.equal(controller.captionTarget.textContent, "Centro")

  await controller.afterRender()
  assert.equal(fetch.mock.callCount(), 1)
  assert.deepEqual(draw.mock.calls[0].arguments.slice(1), [approximate.coordinates, approximate.precision])
})

test("Turbo never renders a late exact response or reloads a removed booking map", async (t) => {
  const controller = bookingMap()
  let finish
  const fetch = t.mock.method(globalThis, "fetch", () => new Promise((resolve) => { finish = resolve }))
  const draw = t.mock.method(controller, "draw", () => {})
  const pending = controller.loadLocation()

  controller.beforeRender()
  controller.element.isConnected = false
  controller.afterRender()
  finish({ ok: true, json: async () => ({ precision: "exact", coordinates: [-43, -23] }) })
  await pending

  assert.equal(controller.canvasTarget.hidden, true)
  assert.equal(fetch.mock.callCount(), 1)
  assert.equal(draw.mock.callCount(), 0)
})

function pinsMapbox(added, fitted) {
  return {
    Map: class {
      constructor(settings) { this.settings = settings; this.events = {} }
      once(event, callback) { this.events[event] = callback }
      fitBounds(bounds, options) { fitted.push({ points: bounds.points, options }) }
      remove() {}
    },
    Marker: class {
      constructor(options) { this.options = options }
      setLngLat(coordinates) { this.coordinates = coordinates; return this }
      addTo() { added.push({ ...this.options, coordinates: this.coordinates }); return this }
    },
    LngLatBounds: class {
      constructor(...points) { this.points = points }
      extend(point) { this.points.push(point) }
    }
  }
}

function fakeDom(t) {
  const node = () => ({ attributes: {}, children: [], setAttribute(name, value) { this.attributes[name] = value },
                        append(child) { this.children.push(child) } })
  const originalDocument = globalThis.document
  globalThis.document = { createElement: node, createElementNS: node }
  t.after(() => { globalThis.document = originalDocument })
}

test("only a response with a pins list turns the map into a pins map, and odd pins are dropped", (t) => {
  const { controller } = preview(t)

  assert.equal(controller.pinsOverlay({ coordinates: [-42, -22], precision: "exact" }), undefined)
  assert.deepEqual(controller.pinsOverlay({
    marker: "admin",
    pins: [
      { kind: "cleaner", coordinates: [-43.19, -22.97], label: "Rita" },
      { kind: "script", coordinates: [-43.19, -22.97] },
      { kind: "host", coordinates: ["-43", -22] },
      { kind: "host", coordinates: [-43.2] },
      null
    ]
  }), { marker: undefined, pins: [{ kind: "cleaner", coordinates: [-43.19, -22.97], label: "Rita" }] })
})

test("a pins map draws colored role markers without a logo and fits them all", (t) => {
  const { controller } = preview(t)
  controller.previewAddress = controller.addressKey(controller.formAddress())
  fakeDom(t)
  const added = []
  const fitted = []
  const mapbox = pinsMapbox(added, fitted)
  const area = t.mock.method(controller, "drawApproximateArea", () => {})
  controller.overlay = controller.pinsOverlay({
    marker: "host",
    pins: [
      { kind: "cleaner", coordinates: [-43.19, -22.97], label: "<b>Rita</b>" },
      { kind: "cleaner", coordinates: [-43.18, -22.96], label: 7 }
    ]
  })

  controller.draw(mapbox, [-43.185, -22.972], "approximate_neighborhood")
  assert.equal(controller.map.settings.interactive, true)
  assert.equal(controller.map.settings.cooperativeGestures, true)
  controller.map.events.load()

  assert.equal(area.mock.callCount(), 0)
  assert.deepEqual(added.map((pin) => pin.element.className),
                   ["sabai-map-pin sabai-map-pin-cleaner", "sabai-map-pin sabai-map-pin-cleaner", "sabai-map-pin sabai-map-pin-host"])
  assert.deepEqual(added.at(-1).coordinates, [-43.185, -22.972])
  assert.equal(added.at(-1).element.title, "Your property")
  assert.equal(added[0].element.title, "<b>Rita</b>")
  assert.equal(added[0].element.attributes["aria-label"], "<b>Rita</b>")
  assert.equal(added[1].element.title, undefined)
  assert.equal(added[0].element.children.length, 0)
  assert.equal(fitted.length, 1)
  assert.equal(fitted[0].points.length, 4)
  assert.equal(fitted[0].options.maxZoom, 14)
  assert.ok(fitted[0].options.padding.bottom > fitted[0].options.padding.top)
})

test("a pins map without pins keeps the center and its marker, and a reset forgets the pins", (t) => {
  const { controller } = preview(t)
  controller.previewAddress = controller.addressKey(controller.formAddress())
  fakeDom(t)
  const added = []
  const fitted = []
  controller.overlay = controller.pinsOverlay({ marker: "cleaner", pins: [] })

  controller.draw(pinsMapbox(added, fitted), [-43.2, -22.9], "approximate_neighborhood")
  controller.map.events.load()

  assert.deepEqual(added.map((pin) => pin.element.className), ["sabai-map-pin sabai-map-pin-cleaner"])
  assert.equal(fitted.length, 0)

  controller.reset()
  assert.equal(controller.overlay, undefined)
})

test("a static map uses the embedded points and keeps the localized caption", (t) => {
  const controller = bookingMap()
  controller.hasInitialLocationValue = true
  controller.initialLocationValue = {
    coordinates: [-43.2, -22.9], precision: "approximate_neighborhood", pins: []
  }
  controller.captionTarget.textContent = "Localização aproximada do bairro"
  const load = t.mock.method(controller, "loadLocation")
  controller.connect()

  assert.deepEqual(load.mock.calls[0].arguments, [{}, controller.initialLocationValue])
  controller.overlay = controller.pinsOverlay(controller.initialLocationValue)
  controller.draw(pinsMapbox([], []), controller.initialLocationValue.coordinates, "approximate_neighborhood")
  controller.map.events.load()
  assert.equal(controller.captionTarget.textContent, "Localização aproximada do bairro")
})

test("numbered markers keep list numbers, offset shared points and use the existing bounds", (t) => {
  const controller = bookingMap()
  fakeDom(t)
  const added = []
  const fitted = []
  const coordinates = [-43.22, -22.98]
  controller.overlay = controller.pinsOverlay({ pins: [
    { kind: "appointment", coordinates, number: 1, label: "1. Confirmed cleaning" },
    { kind: "opportunity", coordinates, number: 3, label: "3. Compatible opportunity" },
    { kind: "opportunity", coordinates: [-43.18, -22.96], number: 4, label: "4. Compatible opportunity" },
    { kind: "opportunity", coordinates, number: "5" }
  ] })

  controller.draw(pinsMapbox(added, fitted), coordinates, "approximate_neighborhood")
  controller.map.events.load()
  assert.deepEqual(added.map(({ element }) => element.textContent), ["1", "3", "4"])
  assert.deepEqual(added.map(({ element }) => element.className), [
    "sabai-map-pin sabai-map-pin-appointment sabai-map-pin-numbered",
    "sabai-map-pin sabai-map-pin-opportunity sabai-map-pin-numbered",
    "sabai-map-pin sabai-map-pin-opportunity sabai-map-pin-numbered"
  ])
  assert.equal(added[1].element.attributes["aria-label"], "3. Compatible opportunity")
  assert.deepEqual(added.map(({ offset }) => offset), [[0, 0], [34, 0], [0, 0]])
  assert.deepEqual(added.map((pin) => pin.coordinates), [coordinates, coordinates, [-43.18, -22.96]])
  assert.equal(fitted.length, 1)
})

test("numbered maps fit after a hidden floating panel becomes visible and disconnect on reset", (t) => {
  const controller = bookingMap()
  fakeDom(t)
  const coordinates = [-43.22, -22.98]
  controller.overlay = controller.pinsOverlay({
    pins: [{ kind: "appointment", coordinates, number: 1, label: "1. Confirmed cleaning" }]
  })
  const originalObserver = globalThis.ResizeObserver
  let observer
  globalThis.ResizeObserver = class {
    constructor(resize) { this.resize = resize; observer = this }
    observe = t.mock.fn()
    disconnect = t.mock.fn()
  }
  t.after(() => { globalThis.ResizeObserver = originalObserver })
  const fitted = []
  controller.draw(pinsMapbox([], fitted), coordinates, "approximate_neighborhood")
  const resizeMap = controller.map.resize = t.mock.fn()
  controller.map.events.load()

  assert.deepEqual(observer.observe.mock.calls[0].arguments, [controller.canvasTarget])
  observer.resize()
  assert.equal(fitted.length, 0)
  controller.canvasTarget.clientWidth = 250
  observer.resize()
  assert.equal(resizeMap.mock.callCount(), 1)
  assert.equal(fitted.length, 1)

  controller.reset()
  assert.equal(observer.disconnect.mock.callCount(), 1)
})
