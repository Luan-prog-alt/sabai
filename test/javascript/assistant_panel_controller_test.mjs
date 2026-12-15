import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/assistant_panel_controller.js", import.meta.url), "utf8")
const { default: AssistantPanelController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller { dispatch() {} }"
  ))
)

test("opening moves focus into the panel, minimizing keeps the draft, and closing clears it", (t) => {
  const originalRAF = globalThis.requestAnimationFrame
  globalThis.requestAnimationFrame = (callback) => callback()
  t.after(() => {
    globalThis.requestAnimationFrame = originalRAF
  })

  let focused
  const element = () => ({ focus() { focused = this } })
  const launcher = { ...element(), setAttribute(name, value) { this[name] = value } }
  const title = element()
  const field = { ...element(), value: "Draft question" }
  const panel = { hidden: true }
  const controller = Object.assign(new AssistantPanelController(), {
    element: { isConnected: true },
    bodyTarget: { scrollTop: 0, scrollHeight: 800 },
    launcherTarget: launcher,
    titleTarget: title,
    panelTarget: panel,
    composerTarget: { querySelector: () => field }
  })

  controller.toggle()
  assert.equal(panel.hidden, false)
  assert.equal(launcher["aria-expanded"], "true")
  assert.equal(focused, title)

  controller.minimize()
  assert.equal(panel.hidden, true)
  assert.equal(launcher["aria-expanded"], "false")
  assert.equal(focused, launcher)
  assert.equal(field.value, "Draft question")

  controller.toggle()
  controller.suggest({ currentTarget: { textContent: " What cleanings do I have tomorrow? " } })
  assert.equal(field.value, "What cleanings do I have tomorrow?")
  assert.equal(focused, field)

  controller.close()
  assert.equal(panel.hidden, true)
  assert.equal(field.value, "")
  assert.equal(focused, launcher)
})

function panelState() {
  const field = { value: "Which cleanings are coming up?", readOnly: false }
  const submit = { disabled: false }
  const history = { children: ["Earlier answer"], replaceChildren() { this.children = [] } }
  const notice = { message: null, replaceChildren(message) { this.message = message } }
  const controller = Object.assign(new AssistantPanelController(), {
    element: { id: "workspace-assistant-cleaner-1-direct-session" },
    launcherTarget: { setAttribute() {} },
    panelTarget: { hidden: false },
    composerTarget: { querySelector: (selector) => selector === "textarea" ? field : submit },
    loadingTarget: { hidden: true },
    historyTarget: history,
    noticeTarget: notice
  })
  return { controller, field, submit, history, notice }
}

test("pending submissions block duplicates and Turbo errors retain the draft for retry", () => {
  const { controller, field, submit, history } = panelState()
  const formSubmission = {}
  controller.start({ detail: { formSubmission } })

  let prevented = false
  controller.guard({ preventDefault: () => { prevented = true } })
  assert.equal(prevented, true)
  assert.equal(submit.disabled, true)
  assert.equal(field.readOnly, true)
  assert.equal(controller.loadingTarget.hidden, false)

  const fetchResponse = { contentType: "text/vnd.turbo-stream.html; charset=utf-8" }
  controller.finish({ detail: { formSubmission, success: false, fetchResponse } })
  assert.equal(submit.disabled, false)
  assert.equal(field.value, "Which cleanings are coming up?")
  assert.equal(controller.loadingTarget.hidden, true)

  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: { formSubmission, success: true, fetchResponse } })
  assert.equal(field.value, "")
  assert.deepEqual(history.children, ["Earlier answer"])
})

test("navigation keeps same-session history and clears it before a new identity is rendered", () => {
  const { controller, field, history } = panelState()
  let stopped = false
  const formSubmission = { stop() { stopped = true } }
  controller.start({ detail: { formSubmission } })
  const visit = (querySelector) => controller.resetIfIdentityChanges({ detail: { newBody: { querySelector } } })

  visit((selector) => selector === `#${controller.element.id}` ? {} : null)
  assert.equal(stopped, false)
  assert.deepEqual(history.children, ["Earlier answer"])

  visit(() => null)
  assert.equal(stopped, true)
  assert.deepEqual(history.children, [])
  assert.equal(field.value, "")
  assert.equal(controller.panelTarget.hidden, true)
})

test("network errors announce a retry and keep the question", (t) => {
  const { controller, field, notice } = panelState()
  const originalDocument = globalThis.document
  globalThis.document = { createElement: () => ({ setAttribute(name, value) { this[name] = value } }) }
  t.after(() => { globalThis.document = originalDocument })
  const formSubmission = {}
  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: { formSubmission, success: false } })
  assert.equal(notice.message.role, "alert")
  assert.match(notice.message.textContent, /try again/)
  assert.equal(field.value, "Which cleanings are coming up?")
})

test("scroll restoration runs after rendering and skips hidden or detached panels", (t) => {
  const originalRAF = globalThis.requestAnimationFrame
  const frames = []
  globalThis.requestAnimationFrame = (callback) => frames.push(callback)
  t.after(() => {
    globalThis.requestAnimationFrame = originalRAF
  })

  const controller = Object.assign(new AssistantPanelController(), {
    element: { isConnected: true },
    panelTarget: { hidden: false },
    bodyTarget: { scrollTop: 0, scrollHeight: 800 }
  })

  controller.scrollToBottom()
  assert.equal(controller.bodyTarget.scrollTop, 0)
  frames.shift()()
  assert.equal(controller.bodyTarget.scrollTop, 800)

  controller.bodyTarget.scrollTop = 0
  controller.panelTarget.hidden = true
  controller.scrollToBottom()
  frames.shift()()
  assert.equal(controller.bodyTarget.scrollTop, 0)

  controller.panelTarget.hidden = false
  controller.element.isConnected = false
  controller.scrollToBottom()
  frames.shift()()
  assert.equal(controller.bodyTarget.scrollTop, 0)
})
