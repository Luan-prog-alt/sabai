import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/landing_chat_controller.js", import.meta.url), "utf8")
const { default: LandingChatController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

test("the first submission compacts the card and appended replies scroll only the history", (t) => {
  const controller = new LandingChatController()
  controller.element = { dataset: {} }
  controller.historyTarget = { lastElementChild: null, scrollTop: 0, scrollHeight: 0 }
  let onAppend
  let observing = false
  const originalWindow = globalThis.window
  globalThis.window = { matchMedia: () => ({ matches: false }) }
  t.after(() => { globalThis.window = originalWindow })
  const originalObserver = globalThis.MutationObserver
  t.after(() => { globalThis.MutationObserver = originalObserver })
  globalThis.MutationObserver = class {
    constructor(callback) { onAppend = callback }
    observe(target, options) {
      assert.equal(target, controller.historyTarget)
      assert.deepEqual(options, { childList: true })
      observing = true
    }
    disconnect() { observing = false }
  }

  controller.connect()
  assert.equal(observing, true)
  assert.equal(Object.hasOwn(controller.element.dataset, "chatStarted"), false)

  controller.start()
  assert.equal(Object.hasOwn(controller.element.dataset, "chatStarted"), true)

  controller.historyTarget.lastElementChild = {}
  for (const height of [350, 720]) {
    controller.historyTarget.scrollHeight = height
    onAppend()
    assert.equal(controller.historyTarget.scrollTop, height)
  }

  controller.disconnect()
  assert.equal(observing, false)
})

test("desktop scrolls after the composer settles and cancels a queued scroll on disconnect", (t) => {
  const originalWindow = globalThis.window
  const originalRequest = globalThis.requestAnimationFrame
  const originalCancel = globalThis.cancelAnimationFrame
  t.after(() => {
    globalThis.window = originalWindow
    globalThis.requestAnimationFrame = originalRequest
    globalThis.cancelAnimationFrame = originalCancel
  })
  const frames = new Map()
  let nextFrame = 0
  globalThis.window = { matchMedia: () => ({ matches: true }) }
  globalThis.requestAnimationFrame = (callback) => {
    nextFrame += 1
    frames.set(nextFrame, callback)
    return nextFrame
  }
  globalThis.cancelAnimationFrame = (frame) => frames.delete(frame)

  const controller = Object.assign(new LandingChatController(), {
    element: { dataset: {} },
    historyTarget: { lastElementChild: {}, scrollTop: 0, scrollHeight: 350 },
    observer: { disconnect() {} }
  })
  controller.showLatestMessage()
  controller.showLatestMessage()
  assert.equal(frames.size, 1)
  assert.equal(controller.historyTarget.scrollTop, 0)
  controller.historyTarget.scrollHeight = 720
  const [frame, scroll] = frames.entries().next().value
  frames.delete(frame)
  scroll()
  assert.equal(controller.historyTarget.scrollTop, 720)

  controller.showLatestMessage()
  controller.disconnect()
  assert.equal(frames.size, 0)
})

function setupRotationEnv(t, { reducedMotion = false } = {}) {
  const originalWindow = globalThis.window
  const originalDocument = globalThis.document
  const originalObserver = globalThis.MutationObserver
  const originalSetInterval = globalThis.setInterval
  const originalClearInterval = globalThis.clearInterval
  const originalSetTimeout = globalThis.setTimeout
  const originalClearTimeout = globalThis.clearTimeout

  const intervals = new Map()
  const timeouts = new Map()
  let nextId = 1

  globalThis.window = {
    matchMedia: (query) => ({ matches: query.includes("prefers-reduced-motion") ? reducedMotion : false })
  }
  globalThis.document = { visibilityState: "visible", activeElement: null }
  globalThis.MutationObserver = class {
    observe() {}
    disconnect() {}
  }
  globalThis.setInterval = (fn, ms) => {
    const id = nextId++
    intervals.set(id, { fn, ms })
    return id
  }
  globalThis.clearInterval = (id) => { intervals.delete(id) }
  globalThis.setTimeout = (fn, ms) => {
    const id = nextId++
    timeouts.set(id, { fn, ms })
    return id
  }
  globalThis.clearTimeout = (id) => { timeouts.delete(id) }

  t.after(() => {
    globalThis.window = originalWindow
    globalThis.document = originalDocument
    globalThis.MutationObserver = originalObserver
    globalThis.setInterval = originalSetInterval
    globalThis.clearInterval = originalClearInterval
    globalThis.setTimeout = originalSetTimeout
    globalThis.clearTimeout = originalClearTimeout
  })

  const classes = new Set()
  const field = {
    value: "",
    placeholder: "How does Sabai work for hosts?",
    classList: {
      add: (name) => classes.add(name),
      remove: (name) => classes.delete(name),
      contains: (name) => classes.has(name)
    }
  }
  const controller = Object.assign(new LandingChatController(), {
    element: { dataset: {}, querySelector: () => field },
    historyTarget: { lastElementChild: null, scrollTop: 0, scrollHeight: 0 },
    questionsValue: ["O que é o Sabai?", "O que é um Host?", "O que é turnover?"],
    intervalValue: 5000
  })

  return { controller, field, intervals, timeouts }
}

test("rotates localized placeholders every 5s, pauses on focus or typing, and never replaces user input", (t) => {
  const { controller, field, intervals, timeouts } = setupRotationEnv(t)

  controller.connect()
  assert.equal(field.placeholder, "O que é o Sabai?")
  assert.equal(intervals.size, 1)
  const [intervalEntry] = [...intervals.values()]
  assert.equal(intervalEntry.ms, 5000)

  intervalEntry.fn()
  assert.equal(field.classList.contains("is-placeholder-fading"), true)
  const [fadeEntry] = [...timeouts.values()]
  assert.equal(fadeEntry.ms, 460)
  fadeEntry.fn()
  assert.equal(field.placeholder, "O que é um Host?")
  assert.equal(field.classList.contains("is-placeholder-fading"), false)

  controller.pauseRotation({ target: field })
  assert.equal(intervals.size, 0)

  field.value = "Minha pergunta"
  controller.resumeRotation({ target: field })
  assert.equal(intervals.size, 0)
  assert.equal(field.value, "Minha pergunta")

  field.value = ""
  controller.resumeRotation({ target: field })
  assert.equal(intervals.size, 1)

  controller.disconnect()
  assert.equal(intervals.size, 0)
})

test("respects prefers-reduced-motion by showing the first localized question without rotating", (t) => {
  const { controller, field, intervals } = setupRotationEnv(t, { reducedMotion: true })

  controller.connect()
  assert.equal(field.placeholder, "O que é o Sabai?")
  assert.equal(intervals.size, 0)
})
