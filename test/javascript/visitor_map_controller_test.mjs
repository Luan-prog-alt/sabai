import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/visitor_map_controller.js", import.meta.url), "utf8")
const { default: VisitorMapController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

test("the hero waits for a contextual reply, even if the session has an audience", (t) => {
  const controller = new VisitorMapController()
  controller.deferUntilReplyValue = true
  const load = t.mock.method(controller, "load", () => { controller.audience = "host" })
  controller.connect()
  for (const dataset of [
    { audience: "host", contextualReply: "false" },
    { audience: "", contextualReply: "true" },
    { audience: "unknown", contextualReply: "true" }
  ]) {
    controller.signalTargetConnected({ dataset })
  }
  assert.equal(load.mock.callCount(), 0)

  const reply = { dataset: { audience: "host", contextualReply: "true" } }
  controller.signalTargetConnected(reply)
  controller.signalTargetConnected(reply)
  assert.equal(load.mock.callCount(), 1)
})

test("the hero reveals accessible map markers once Mapbox loads and restores the illustration on failure", (t) => {
  const elements = []
  const originalDocument = globalThis.document
  globalThis.document = {
    createElement() {
      const element = {
        attributes: {},
        children: [],
        setAttribute(name, value) { this.attributes[name] = value },
        append(child) { this.children.push(child) }
      }
      elements.push(element)
      return element
    }
  }
  t.after(() => { globalThis.document = originalDocument })

  const fitted = []
  const callbacks = {}
  const controller = new VisitorMapController()
  Object.assign(controller, {
    deferUntilReplyValue: true,
    element: { dataset: { mapState: "loading" } },
    markers: [],
    tokenValue: "test-token",
    canvasTarget: { hidden: true },
    captionTarget: { textContent: "" },
    located: false
  })
  const mapbox = {
    Map: class {
      constructor(options) { this.options = options }
      fitBounds(bounds, options) { fitted.push({ bounds, options }) }
      once(event, callback) { callbacks[event] = callback }
    },
    Marker: class {
      constructor({ element }) { this.element = element }
      setLngLat(coordinates) { this.coordinates = coordinates; return this }
      addTo() { return this }
      remove() {}
    },
    LngLatBounds: class {
      constructor(...coordinates) { this.coordinates = coordinates }
      extend(coordinates) { this.coordinates.push(coordinates) }
    }
  }

  controller.draw(mapbox, [{ kind: "cleaner", count: 2, coordinates: [-43.19, -22.97] }])

  assert.equal(controller.canvasTarget.hidden, false)
  assert.equal(controller.element.dataset.mapState, "loading")
  callbacks.load()
  assert.equal(controller.element.dataset.mapState, "ready")
  assert.equal(controller.markers[0].element.className, "sabai-map-pin sabai-map-pin-cleaner")
  assert.equal(controller.markers[0].element.attributes["aria-label"], "2 cleaners around here")
  assert.equal(controller.markers[0].element.children.length, 0)
  assert.equal(elements.length, 1)
  assert.equal(fitted.length, 1)
  controller.unavailable()
  assert.equal(controller.element.dataset.mapState, "fallback")
  assert.deepEqual(controller.markers, [])
})
