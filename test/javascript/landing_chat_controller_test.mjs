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
