import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const readController = (name) => readFile(new URL(`../../app/javascript/controllers/${name}_controller.js`, import.meta.url), "utf8")
const moduleUrl = (source) => "data:text/javascript," + encodeURIComponent(source)
const sharedSource = (await readController("assistant_mascot")).replace(
  'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
)
const source = (await readController("visitor_mascot")).replace(
  '"controllers/assistant_mascot_controller"', JSON.stringify(moduleUrl(sharedSource))
)
const { default: VisitorMascotController } = await import(moduleUrl(source))

function mascot() {
  const moods = []
  const svg = { dispatchEvent(event) { moods.push(event.detail.state) } }
  const controller = Object.assign(new VisitorMascotController(), {
    element: { contains: () => true },
    figureTargets: [{ querySelector: () => svg }]
  })
  return { controller, moods }
}

function reply(outcome, attributes = new Set()) {
  return {
    isConnected: true,
    dataset: { assistantOutcome: outcome },
    attributes,
    hasAttribute: (name) => attributes.has(name),
    setAttribute: (name) => attributes.add(name)
  }
}

test("the public textarea drives listening and a successful HTTP stream waits for a rendered outcome", async () => {
  const { controller, moods } = mascot()
  controller.listen({ target: { matches: (selector) => selector === "textarea[name='visitor_chat[question]']" } })
  controller.start()
  controller.finish({ detail: { success: true, fetchResponse: { contentType: "text/vnd.turbo-stream.html" } } })
  assert.deepEqual(moods, ["listening", "thinking"])
  controller.responseTargetConnected(reply("answered"))
  await Promise.resolve()
  assert.equal(moods.at(-1), "success")
  controller.disconnect()
})

test("partial, outside, and no-answer replies settle without celebrating, including restored snapshots", async () => {
  for (const outcome of ["partial", "outside", "no_answer"]) {
    const { controller, moods } = mascot()
    controller.start()
    const fragment = reply(outcome)
    controller.responseTargetConnected(fragment)
    await Promise.resolve()
    assert.deepEqual(moods, ["thinking", "confused"])
    assert.equal(controller.pending, false)

    const restored = mascot()
    restored.controller.responseTargetConnected(reply(outcome, new Set(fragment.attributes)))
    await Promise.resolve()
    assert.deepEqual(restored.moods, [])
  }
})

test("the terminal invitation settles an already-finished request without a reaction", async () => {
  const { controller, moods } = mascot()
  controller.start()
  controller.responseTargetConnected(reply("finished"))
  await Promise.resolve()
  assert.deepEqual(moods, ["thinking", "idle"])
  assert.equal(controller.pending, false)
})
