import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/flash_controller.js", import.meta.url), "utf8")
const { default: FlashController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function createElement() {
  const classes = new Set()
  const listeners = new Map()
  return {
    removed: false,
    classList: {
      add: (name) => classes.add(name),
      contains: (name) => classes.has(name)
    },
    addEventListener: (event, fn) => listeners.set(event, fn),
    trigger: (event) => listeners.get(event)?.(),
    remove() { this.removed = true }
  }
}

function createTimers(t) {
  let nextId = 1
  const scheduled = new Map()
  const originalSet = globalThis.setTimeout
  const originalClear = globalThis.clearTimeout

  globalThis.setTimeout = (fn, ms) => {
    const id = nextId++
    scheduled.set(id, { fn, ms })
    return id
  }
  globalThis.clearTimeout = (id) => {
    scheduled.delete(id)
  }

  t.after(() => {
    globalThis.setTimeout = originalSet
    globalThis.clearTimeout = originalClear
  })

  return scheduled
}

function createFlash(timeoutValue) {
  const element = createElement()
  const controller = Object.assign(new FlashController(), { element, timeoutValue })
  return { controller, element }
}

test("success flashes auto-dismiss after 3s, info after 5s, and persistent errors stay open", (t) => {
  const scheduled = createTimers(t)

  const success = createFlash(3000)
  success.controller.connect()
  assert.equal(scheduled.size, 1)
  const [successEntry] = [...scheduled.values()]
  assert.equal(successEntry.ms, 3000)
  successEntry.fn()
  assert.equal(success.element.classList.contains("is-leaving"), true)
  success.element.trigger("transitionend")
  assert.equal(success.element.removed, true)

  const info = createFlash(5000)
  info.controller.connect()
  assert.equal([...scheduled.values()].at(-1).ms, 5000)
  info.controller.disconnect()

  const error = createFlash(0)
  error.controller.connect()
  assert.equal(scheduled.size, 0)
  assert.equal(error.element.removed, false)
})

test("manual dismiss respects prefers-reduced-motion and clears timers", (t) => {
  const scheduled = createTimers(t)
  const originalWindow = globalThis.window
  globalThis.window = { matchMedia: () => ({ matches: true }) }
  t.after(() => { globalThis.window = originalWindow })

  const { controller, element } = createFlash(3000)
  controller.connect()
  assert.equal(scheduled.size, 1)

  controller.dismiss()
  assert.equal(scheduled.size, 0)
  assert.equal(element.removed, true)
  assert.equal(element.classList.contains("is-leaving"), false)
})

test("pause and resume preserve remaining time without creating duplicate timers", (t) => {
  const scheduled = createTimers(t)
  const originalNow = Date.now
  let now = 1000
  Date.now = () => now
  t.after(() => { Date.now = originalNow })

  const { controller } = createFlash(3000)
  controller.connect()
  assert.equal(scheduled.size, 1)

  now = 2200
  controller.pause()
  assert.equal(scheduled.size, 0)

  controller.resume()
  controller.resume()
  assert.equal(scheduled.size, 1)
  assert.equal([...scheduled.values()][0].ms, 1800)
  controller.disconnect()
  assert.equal(scheduled.size, 0)
})

test("beforeCache removes stale flash immediately and reconnect avoids duplicate timers", (t) => {
  const scheduled = createTimers(t)
  const { controller, element } = createFlash(3000)

  controller.connect()
  controller.connect()
  assert.equal(scheduled.size, 1)

  controller.beforeCache()
  assert.equal(scheduled.size, 0)
  assert.equal(element.removed, true)
})
