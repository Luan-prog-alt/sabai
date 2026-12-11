import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

// Exercise the real controller without requiring a browser or an extra JS dependency.
const source = await readFile(new URL("../../app/javascript/controllers/postal_code_controller.js", import.meta.url), "utf8")
const { default: PostalCodeController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function form(country = "BR") {
  const controller = new PostalCodeController()
  controller.countryTarget = { value: country }
  controller.postalCodeTarget = {
    value: "", selectionStart: 0, selectionEnd: 0,
    dispatchEvent() {},
    setSelectionRange(start, end) {
      this.selectionStart = start
      this.selectionEnd = end
    },
    removeAttribute(name) {
      if (name === "maxlength") delete this.maxLength
    }
  }
  const classes = new Set()
  controller.statusTarget = {
    classes,
    classList: { toggle(name, enabled) { if (enabled) classes.add(name); else classes.delete(name) } }
  }
  controller.successTarget = { hidden: true }
  for (const field of ["street", "neighborhood", "city", "state"]) controller[`${field}Target`] = { value: "" }
  controller.postalCodeTarget.focus = () => {}
  controller.applyTarget = {}
  controller.searchTarget = { setAttribute() {} }
  controller.connect()
  return controller
}

function insert(controller, text) {
  const input = controller.postalCodeTarget
  const { value, selectionStart, selectionEnd, maxLength } = input
  const room = maxLength === undefined ? text.length : maxLength - value.length + selectionEnd - selectionStart
  const inserted = text.slice(0, Math.max(0, room))
  input.value = value.slice(0, selectionStart) + inserted + value.slice(selectionEnd)
  const caret = selectionStart + inserted.length
  input.setSelectionRange(caret, caret)
  controller.postalCodeChanged()
}

test("all eight sequential digits fit with the hyphen and the leading zero", () => {
  const controller = form()
  const input = controller.postalCodeTarget
  assert.equal(input.maxLength, 9)
  assert.equal(input.inputMode, "numeric")

  for (const digit of "01001000") insert(controller, digit)

  assert.equal(input.value, "01001-000")
  assert.equal(input.selectionStart, 9)
})

test("pasting an unmasked or masked CEP produces the same value", () => {
  for (const cep of ["01001000", "01001-000"]) {
    const controller = form()
    insert(controller, cep)
    assert.equal(controller.postalCodeTarget.value, "01001-000")
  }
})

test("backspace and delete next to the separator remove a digit and allow editing", () => {
  for (const [type, caret, expected, edited] of [
    ["deleteContentBackward", 6, "01000-00", "01001-000"],
    ["deleteContentForward", 5, "01001-00", "01001-900"]
  ]) {
    const controller = form()
    const input = controller.postalCodeTarget
    insert(controller, "01001000")
    input.setSelectionRange(caret, caret)
    controller.skipCepSeparator({ inputType: type })

    const deletion = input.selectionStart - (type === "deleteContentBackward" ? 1 : 0)
    input.value = input.value.slice(0, deletion) + input.value.slice(deletion + 1)
    input.setSelectionRange(deletion, deletion)
    controller.postalCodeChanged()
    assert.equal(input.value, expected)

    insert(controller, type === "deleteContentBackward" ? "1" : "9")
    assert.equal(input.value, edited)
  }
})

test("only search sends the normalized eight digits to the endpoint", async (t) => {
  const controller = form()
  controller.urlValue = "/host/postal_code.json"
  t.mock.method(globalThis, "fetch", async (url) => {
    assert.equal(url.searchParams.get("cep"), "01001000")
    return { json: async () => ({ status: "not_found", address: {} }) }
  })
  const fetchMock = globalThis.fetch.mock
  const previousWindow = globalThis.window
  globalThis.window = { location: { origin: "http://localhost" } }
  t.after(() => { globalThis.window = previousWindow })

  insert(controller, "01001")
  await controller.search()
  assert.equal(fetchMock.callCount(), 0)
  insert(controller, "000")
  assert.equal(fetchMock.callCount(), 0)

  controller.postalCodeTarget.value = "01001 - 000"
  await controller.search()
  assert.equal(fetchMock.callCount(), 1)
})

test("switching countries removes the Brazilian limit and leaves foreign codes intact", () => {
  const controller = form()
  controller.countryTarget.value = "GB"
  controller.countryChanged()
  insert(controller, "SW1A  1AA  ")

  assert.equal(controller.postalCodeTarget.value, "SW1A  1AA  ")
  assert.equal(controller.postalCodeTarget.maxLength, undefined)
  assert.equal(controller.postalCodeTarget.inputMode, "text")
  assert.equal(controller.searchTarget.hidden, true)
})


const address = { street: "Rua de Teste", neighborhood: "Vila Nova", city: "Cidade Exemplo", state: "RJ" }

test("complete CEP success shows the check and keeps the announcement accessible", () => {
  const controller = form()
  insert(controller, "01001000")
  controller.showResult({ status: "found", address })

  assert.equal(controller.successTarget.hidden, false)
  assert.equal(controller.statusTarget.classes.has("visually-hidden"), true)
  assert.match(controller.statusTarget.textContent, /CEP found/)
  assert.equal(controller.cityTarget.value, "Cidade Exemplo")

  controller.addressChanged()
  assert.equal(controller.successTarget.hidden, true)
  assert.equal(controller.statusTarget.textContent, "")
  assert.equal(controller.statusTarget.classes.has("visually-hidden"), false)

  controller.showResult({ status: "found", address })
  controller.postalCodeChanged()
  assert.equal(controller.successTarget.hidden, true)
})

test("complete suggestions show the check only after confirmation and partial lookup stays visible", () => {
  const controller = form()
  controller.streetTarget.value = "Manual street"
  controller.showResult({ status: "found", address })

  assert.equal(controller.successTarget.hidden, true)
  assert.equal(controller.streetTarget.value, "Manual street")
  assert.match(controller.statusTarget.textContent, /Suggested changes/)
  assert.equal(controller.statusTarget.classes.has("visually-hidden"), false)
  controller.apply()
  assert.equal(controller.successTarget.hidden, false)
  assert.equal(controller.streetTarget.value, address.street)

  controller.resetLookup()
  controller.showResult({ status: "partial", address: { city: address.city } })
  assert.equal(controller.successTarget.hidden, true)
  assert.match(controller.statusTarget.textContent, /limited address information/)
  assert.equal(controller.statusTarget.classes.has("visually-hidden"), false)
  controller.showResult({ status: "timeout" })
  assert.match(controller.statusTarget.textContent, /timed out/)
})
