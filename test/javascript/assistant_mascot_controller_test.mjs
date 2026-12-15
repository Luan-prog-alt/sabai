import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/assistant_mascot_controller.js", import.meta.url), "utf8")
const { default: AssistantMascotController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function mascot() {
  const events = []
  const svg = { dispatchEvent(event) { events.push(event.detail.state) } }
  const controller = Object.assign(new AssistantMascotController(), {
    element: { contains: () => true },
    figureTargets: [{ querySelector: () => svg }]
  })
  return { controller, events }
}

const stream = { detail: { success: true, fetchResponse: { contentType: "text/vnd.turbo-stream.html" } } }
const response = (outcome) => ({ isConnected: true, dataset: { assistantOutcome: outcome } })

test("the rendered outcome decides the reaction regardless of stream completion order", async () => {
  const { controller, events } = mascot()
  controller.start()
  controller.finish(stream)
  assert.deepEqual(events, ["thinking"])
  const blocked = response("blocked")
  controller.responseTargetConnected(blocked)
  await Promise.resolve()
  assert.equal(events.at(-1), "worried")

  controller.start()
  controller.responseTargetConnected(response("no_match"))
  await Promise.resolve()
  controller.finish(stream)
  assert.equal(events.at(-1), "confused")
  controller.responseTargetConnected(blocked)
  await Promise.resolve()
  assert.equal(events.at(-1), "confused")
})

test("confirmed recovery shows success then relief before settling, and resets clear pending reactions", (t) => {
  const { controller, events } = mascot()
  const timers = new Map()
  let nextId = 0
  t.mock.method(globalThis, "setTimeout", (callback, delay) => {
    timers.set(++nextId, { callback, delay })
    return nextId
  })
  t.mock.method(globalThis, "clearTimeout", (id) => timers.delete(id))

  function advance(delay) {
    const [id, timer] = timers.entries().next().value
    assert.equal(timer.delay, delay)
    timers.delete(id)
    timer.callback()
  }

  controller.start()
  controller.finish({ detail: { success: false } })
  controller.start()
  controller.react("answered")
  advance(950)
  advance(650)
  assert.deepEqual(events, ["thinking", "worried", "thinking", "success", "relieved", "idle"])
  controller.react("data")
  controller.reset()
  assert.equal(timers.size, 0)
  assert.equal(events.at(-1), "idle")
  assert.equal(controller.hadFailure, false)
})

test("partial and outside replies end the pending state without celebrating", async () => {
  for (const outcome of ["partial", "outside"]) {
    const { controller, events } = mascot()
    controller.start()
    controller.finish(stream)
    controller.responseTargetConnected(response(outcome))
    await Promise.resolve()
    assert.deepEqual(events, ["thinking", "confused"])
    assert.equal(controller.pending, false)
  }
})

test("hover and composer activity yield to a pending request", () => {
  const { controller, events } = mascot()
  const question = { target: { matches: () => true } }
  controller.hover()
  controller.rest()
  controller.listen(question)
  controller.leave(question)
  controller.start()
  controller.hover()
  controller.listen(question)
  assert.deepEqual(events, ["hover", "idle", "listening", "idle", "thinking"])
})
