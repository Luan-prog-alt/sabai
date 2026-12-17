import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/assistant_panel_controller.js", import.meta.url), "utf8")
const { default: AssistantPanelController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller { dispatch() {} }"
  ))
)

test("refresh replaces the briefing and badge without touching history or duplicating content", (t) => {
  const originalDocument = globalThis.document
  t.after(() => { globalThis.document = originalDocument })
  let snapshot = {
    innerHTML: "Read these two alerts",
    dataset: { count: "2", label: "2 Sabai updates", severity: "urgent", issueKeys: "one two" },
    content: { cloneNode: () => "briefing" }
  }
  globalThis.document = { getElementById: (id) => id === "account-panel-briefing" ? snapshot : null }
  const { controller, history } = panelState()
  const launcher = controller.launcherTarget
  launcher.setAttribute = (name, value) => { launcher[name] = value }
  const replaced = []
  Object.assign(controller, {
    element: { id: "account-panel" },
    hasBriefingTarget: true,
    briefingTarget: { replaceChildren: (...children) => replaced.push(children) },
    badgeTarget: { hidden: true, dataset: {} },
    briefingLabelTarget: { id: "briefing-label" }
  })
  launcher.removeAttribute = (name) => { delete launcher[name] }

  controller.refreshBriefing()
  controller.refreshBriefing()
  assert.deepEqual(replaced, [["briefing"]])
  assert.equal(controller.badgeTarget.hidden, false)
  assert.equal(controller.badgeTarget.textContent, 2)
  assert.equal(controller.badgeTarget.dataset.severity, "urgent")
  assert.equal(controller.badgeTarget.dataset.pulse, "")
  assert.equal(controller.briefingLabelTarget.textContent, "2 Sabai updates")
  assert.equal(launcher["aria-describedby"], "briefing-label")
  assert.deepEqual(history.children, ["Earlier answer"])

  controller.stopBadgePulse()
  snapshot.innerHTML = "The same issues with updated details"
  snapshot.dataset.severity = "pending"
  controller.refreshBriefing()
  assert.equal(controller.badgeTarget.dataset.severity, "pending")
  assert.equal(controller.badgeTarget.dataset.pulse, undefined)

  snapshot = { innerHTML: "No alerts", dataset: { count: "0" }, content: { cloneNode: () => "empty" } }
  controller.refreshBriefing()
  assert.deepEqual(replaced, [["briefing"], ["briefing"], ["empty"]])
  assert.equal(controller.badgeTarget.hidden, true)
  assert.equal(launcher["aria-describedby"], undefined)
  assert.deepEqual(history.children, ["Earlier answer"])

  snapshot = null
  controller.refreshBriefing()
  assert.deepEqual(replaced.at(-1), [])
})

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

  controller.briefingMarkup = "Current briefing"
  controller.toggle()
  assert.equal(controller.bodyTarget.scrollTop, 0)
  controller.suggest({ currentTarget: { textContent: " What cleanings do I have tomorrow? " } })
  assert.equal(field.value, "What cleanings do I have tomorrow?")
  assert.equal(focused, field)

  controller.close()
  assert.equal(panel.hidden, true)
  assert.equal(field.value, "")
  assert.equal(focused, launcher)
})

test("opening requests a replacement once for the same briefing cancellations", () => {
  const { controller } = panelState()
  const token = { value: "" }
  const submissions = []
  Object.assign(controller, {
    panelTarget: { hidden: true },
    titleTarget: { focus() {} },
    launcherTarget: { setAttribute() {}, focus() {} },
    scrollToBottom() {},
    hasProactiveFormTarget: true,
    replacementKeys: "12",
    conversationTokenTarget: { value: "current-token" },
    proactiveFormTarget: {
      elements: { "assistant[conversation_token]": token },
      requestSubmit() { submissions.push(token.value) }
    }
  })

  controller.toggle()
  controller.minimize()
  controller.toggle()
  assert.deepEqual(submissions, ["current-token"])

  controller.minimize()
  controller.replacementKeys = "12 15"
  controller.toggle()
  assert.deepEqual(submissions, ["current-token", "current-token"])

  controller.hasProactiveTarget = true
  controller.proactiveTarget = { childElementCount: 1 }
  controller.bodyTarget = { scrollTop: 400 }
  controller.scrollAfterUpdate([{ target: controller.proactiveTarget }])
  assert.equal(controller.bodyTarget.scrollTop, 0)
})

test("the timed dashboard schedules one submission and the unread indicator only tracks an actual offer", (t) => {
  const { controller } = panelState()
  const originalTimeout = globalThis.setTimeout
  const originalClear = globalThis.clearTimeout
  const originalWindow = globalThis.window
  const stored = new Map()
  const timers = []
  const sent = []
  globalThis.setTimeout = (action, delay) => timers.push([action, delay])
  globalThis.clearTimeout = () => {}
  globalThis.window = { sessionStorage: { getItem: (key) => stored.get(key), setItem: (key, value) => stored.set(key, value) } }
  t.after(() => {
    globalThis.setTimeout = originalTimeout
    globalThis.clearTimeout = originalClear
    globalThis.window = originalWindow
  })

  controller.hasProactiveFormTarget = true
  controller.submitReplacement = (token) => sent.push(token)
  const snapshot = { dataset: { timedKey: "65", timedDelay: "10000", timedToken: "signed" } }
  controller.scheduleTimedReplacement(snapshot)
  controller.scheduleTimedReplacement(snapshot)
  assert.equal(timers.length, 1)
  assert.equal(timers[0][1], 10000)
  assert.deepEqual(sent, [])
  timers[0][0]()
  assert.deepEqual(sent, ["signed"])

  controller.hasUnreadTarget = controller.hasProactiveTarget = true
  controller.unreadTarget = {}
  controller.proactiveTarget = { querySelector: () => null }
  controller.panelTarget.hidden = true
  controller.updateUnread()
  assert.equal(controller.unreadTarget.hidden, true)
  controller.proactiveTarget.querySelector = () => ({ dataset: { replacementMessage: "65" } })
  controller.updateUnread()
  assert.equal(controller.unreadTarget.textContent, "1")
  controller.panelTarget.hidden = false
  controller.updateUnread()
  assert.equal(controller.unreadTarget.hidden, true)
  assert.equal(controller.proactiveTarget.querySelector().dataset.replacementMessage, "65")
  controller.panelTarget.hidden = true
  controller.readReplacement = undefined
  controller.updateUnread()
  assert.equal(controller.unreadTarget.hidden, true)
})

test("the open panel follows the mobile visual viewport and resets when closed", (t) => {
  const originalWindow = globalThis.window
  const styles = {}
  const fixed = { bottom: 800, right: 400 }
  const insets = () => ({
    bottom: styles["--assistant-keyboard-offset"] || "0px",
    right: styles["--assistant-viewport-right"] || "0px"
  })
  globalThis.window = { innerHeight: 800, innerWidth: 400, getComputedStyle: insets }
  t.after(() => { globalThis.window = originalWindow })
  const { controller } = panelState()
  controller.element.style = { setProperty: (name, value) => { styles[name] = value } }
  controller.element.toggleAttribute = (name, value) => { controller.element[name] = value }
  controller.element.getBoundingClientRect = () => ({
    bottom: fixed.bottom - parseFloat(insets().bottom),
    right: fixed.right - parseFloat(insets().right)
  })
  controller.viewport = { scale: 1, height: 800, width: 400, offsetTop: 0, offsetLeft: 0 }

  controller.fitViewport()
  assert.equal(styles["--assistant-keyboard-offset"], "0px")
  controller.viewport.height = 490
  controller.viewport.offsetTop = 10
  controller.fitViewport()
  assert.equal(styles["--assistant-keyboard-offset"], "300px")
  assert.equal(styles["--assistant-visible-height"], "490px")
  assert.equal(controller.element["data-keyboard-open"], true)

  Object.assign(controller.viewport, { scale: 2, height: 400, width: 200, offsetTop: 120, offsetLeft: 50 })
  controller.fitViewport()
  assert.equal(styles["--assistant-keyboard-offset"], "280px")
  assert.equal(styles["--assistant-visible-height"], "400px")
  assert.equal(styles["--assistant-viewport-right"], "150px")
  assert.equal(styles["--assistant-visible-width"], "200px")
  assert.equal(controller.element["data-keyboard-open"], false)

  controller.panelTarget.hidden = true
  controller.fitViewport()
  assert.equal(styles["--assistant-keyboard-offset"], "0px")
  assert.equal(styles["--assistant-viewport-right"], "0px")
  assert.equal(controller.element["data-keyboard-open"], false)

  controller.panelTarget.hidden = false
  Object.assign(fixed, { bottom: 585.333, right: 390 })
  Object.assign(controller.viewport, { scale: 1, height: 585.333, width: 390, offsetTop: 0, offsetLeft: 0 })
  controller.fitViewport()
  assert.equal(styles["--assistant-keyboard-offset"], "0px")
  assert.equal(styles["--assistant-viewport-right"], "0px")
})

function panelState() {
  const field = { value: "Which cleanings are coming up?", readOnly: false }
  const submit = { disabled: false }
  const history = { children: ["Earlier answer"], replaceChildren() { this.children = [] } }
  const notice = { message: null, replaceChildren(message) { this.message = message } }
  const controller = Object.assign(new AssistantPanelController(), {
    element: {
      id: "workspace-assistant-cleaner-1-direct-session",
      toggleAttribute(name, enabled) { this[name] = enabled }
    },
    launcherTarget: { setAttribute() {} },
    panelTarget: { hidden: false },
    composerTarget: { querySelector: (selector) => selector === "textarea" ? field : submit },
    loadingTarget: { hidden: true },
    transportErrorValue: "Check your connection and try again.",
    historyTarget: history,
    noticeTarget: notice
  })
  return { controller, field, submit, history, notice }
}

test("pending submissions block duplicates and Turbo errors retain the draft for retry", () => {
  const { controller, field, submit, history } = panelState()
  const formSubmission = {}
  controller.start({ detail: { formSubmission } })
  assert.equal(controller.element["data-conversation-started"], true)

  let prevented = false
  controller.guard({ preventDefault: () => { prevented = true } })
  assert.equal(prevented, true)
  assert.equal(submit.disabled, true)
  assert.equal(field.readOnly, true)
  assert.equal(controller.loadingTarget.hidden, false)

  const fetchResponse = { contentType: "text/vnd.turbo-stream.html; charset=utf-8" }
  controller.finish({ detail: { formSubmission, success: false, fetchResponse } })
  assert.equal(controller.element["data-conversation-started"], true)
  assert.equal(submit.disabled, false)
  assert.equal(field.value, "Which cleanings are coming up?")
  assert.equal(controller.loadingTarget.hidden, true)

  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: { formSubmission, success: true, fetchResponse } })
  assert.equal(field.value, "")
  assert.deepEqual(history.children, ["Earlier answer"])
})

test("navigation keeps history and the conversation token until the identity changes", (t) => {
  const { controller, field, history } = panelState()
  const originalWindow = globalThis.window
  globalThis.window = { crypto: { getRandomValues: (bytes) => bytes.fill(42) } }
  t.after(() => { globalThis.window = originalWindow })
  controller.hasConversationTokenTarget = true
  controller.conversationTokenTarget = { value: "old-token" }
  let stopped = false
  const formSubmission = { stop() { stopped = true } }
  controller.start({ detail: { formSubmission } })
  const visit = (querySelector) => controller.resetIfIdentityChanges({ detail: { newBody: { querySelector } } })

  visit((selector) => selector === `#${controller.element.id}` ? {} : null)
  assert.equal(stopped, false)
  assert.deepEqual(history.children, ["Earlier answer"])
  assert.equal(controller.conversationTokenTarget.value, "old-token")

  visit(() => null)
  assert.equal(stopped, true)
  assert.deepEqual(history.children, [])
  assert.equal(controller.conversationTokenTarget.value, "2a".repeat(12))
  assert.equal(controller.element["data-conversation-started"], false)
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
