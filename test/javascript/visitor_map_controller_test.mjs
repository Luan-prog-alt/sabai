import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/visitor_map_controller.js", import.meta.url), "utf8")
const { default: VisitorMapController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

test("public map markers retain accessible role colors without the former logo", (t) => {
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
  const controller = new VisitorMapController()
  Object.assign(controller, {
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
    },
    Marker: class {
      constructor({ element }) { this.element = element }
      setLngLat(coordinates) { this.coordinates = coordinates; return this }
      addTo() { return this }
    },
    LngLatBounds: class {
      constructor(...coordinates) { this.coordinates = coordinates }
      extend(coordinates) { this.coordinates.push(coordinates) }
    }
  }

  controller.draw(mapbox, [{ kind: "cleaner", count: 2, coordinates: [-43.19, -22.97] }])

  assert.equal(controller.canvasTarget.hidden, false)
  assert.equal(controller.markers[0].element.className, "sabai-map-pin sabai-map-pin-cleaner")
  assert.equal(controller.markers[0].element.attributes["aria-label"], "2 cleaners around here")
  assert.equal(controller.markers[0].element.children.length, 0)
  assert.equal(elements.length, 1)
  assert.equal(fitted.length, 1)
})
