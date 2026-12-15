import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/sabai_mascot_controller.js", import.meta.url), "utf8")
const stylesheet = await readFile(new URL("../../app/assets/stylesheets/sabai_mascot.css", import.meta.url), "utf8")
const { default: SabaiMascotController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

const faces = {
  idle: { lid: "idle lid", iris: "idle iris", shine: [0, 0] },
  listening: { lid: "listening lid", iris: "listening iris", shine: [-10, -12] },
  success: { lid: "success lid", shine: [0, 0] }
}

function mascot() {
  const path = () => ({
    attributes: {},
    style: {},
    setAttribute(name, value) { this.attributes[name] = value }
  })
  const element = { dataset: { sabaiMascotState: "idle" } }
  const controller = Object.assign(new SabaiMascotController(), {
    element, facesValue: faces, lidTarget: path(), irisTarget: path(), shineTarget: path()
  })
  const setState = (state, target = element) => controller.setState({ target, detail: { state } })
  return { controller, element, setState }
}

test("only the addressed mascot changes and a closing eye fades the previous iris in place", () => {
  const first = mascot()
  const second = mascot()
  const { lidTarget, irisTarget, shineTarget } = first.controller

  first.setState("listening")
  assert.equal(lidTarget.attributes.d, "listening lid")
  assert.equal(irisTarget.attributes.d, "listening iris")
  assert.equal(shineTarget.style.transform, "translate(-10px, -12px)")
  assert.equal(second.element.dataset.sabaiMascotState, "idle")

  first.setState("success")
  assert.equal(lidTarget.attributes.d, "success lid")
  assert.equal(lidTarget.attributes["stroke-width"], "17")
  assert.equal(irisTarget.attributes.d, "listening iris")
  assert.equal(irisTarget.attributes.opacity, "0")
  assert.equal(shineTarget.attributes.opacity, "0")

  first.setState("idle")
  assert.equal(irisTarget.attributes.d, "idle iris")
  assert.equal(irisTarget.attributes.opacity, "1")
})

test("reconnecting a Turbo-preserved element leaves its pose and ignores duplicate or foreign events", () => {
  const first = mascot()
  first.setState("success")

  const reconnected = Object.assign(new SabaiMascotController(), first.controller)
  const writes = []
  reconnected.lidTarget = { setAttribute(...args) { writes.push(args) } }
  reconnected.setState({ target: first.element, detail: { state: "success" } })
  reconnected.setState({ target: first.element, detail: { state: "constructor" } })
  reconnected.setState({ target: mascot().element, detail: { state: "idle" } })
  assert.deepEqual(writes, [])
  assert.equal(first.element.dataset.sabaiMascotState, "success")

  reconnected.setState({ target: first.element, detail: { state: "listening" } })
  assert.deepEqual(writes, [["d", "listening lid"], ["stroke-width", "10"]])
  assert.equal(first.element.dataset.sabaiMascotState, "listening")
})

test("reduced motion disables animations and transitions only on mascot parts", () => {
  const reducedMotion = stylesheet.split("@media (prefers-reduced-motion: reduce) {")[1]
  assert.ok(reducedMotion)
  for (const part of [".sabai-mascot__body", ".sabai-mascot__eye", ".sabai-mascot__marks", "[data-sabai-mascot-target]"]) {
    assert.ok(reducedMotion.includes(`.sabai-mascot ${part}`))
  }
  assert.match(reducedMotion, /animation: none !important/)
  assert.match(reducedMotion, /transition: none !important/)
})
