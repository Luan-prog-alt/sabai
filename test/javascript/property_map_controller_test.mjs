import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/property_map_controller.js", import.meta.url), "utf8")
const { default: PropertyMapController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function preview(t) {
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
    canvasTarget: { hidden: true }, hasCaptionTarget: true, hasCanvasTarget: true
  })

  const originalDocument = globalThis.document
  globalThis.document = { querySelector: () => ({ content: "test-csrf-token" }) }
  t.after(() => { globalThis.document = originalDocument })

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
  controller.previewAddress = JSON.stringify(controller.formAddress())
  const options = []
  const mapbox = { Map: class {
    constructor(settings) { options.push(settings); this.events = {} }
    once(event, callback) { this.events[event] = callback }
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
