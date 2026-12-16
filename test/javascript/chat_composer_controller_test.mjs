import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/chat_composer_controller.js", import.meta.url), "utf8")
const { default: ChatComposerController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"',
    "class Controller { dispatch() {} }"
  ))
)

function element() {
  const node = {
    children: [], dataset: {}, attributes: {}, hidden: false, disabled: false, readOnly: false,
    value: "", textContent: "", className: "", isConnected: true, scrollTop: 0, scrollHeight: 10,
    append(...children) { this.children.push(...children); children.forEach((child) => { child.parentElement = this }) },
    appendChild(child) { this.append(child) },
    remove() {
      this.isConnected = false
      if (this.parentElement) this.parentElement.children = this.parentElement.children.filter((child) => child !== this)
    },
    replaceChildren(...children) { this.children = []; this.append(...children) },
    setAttribute(name, value) { this.attributes[name] = value },
    closest() { return null },
    focus() { globalThis.document.activeElement = this },
    requestSubmit() { this.requested = true }
  }
  return node
}

function setup(t, mode = "public") {
  const originalDocument = globalThis.document
  const originalMutationObserver = globalThis.MutationObserver
  globalThis.MutationObserver = class {
    observe() {}
    disconnect() {}
  }
  globalThis.document = {
    activeElement: null,
    body: element(),
    createElement: () => element(),
    createTextNode: (text) => ({ textContent: text })
  }
  t.after(() => {
    globalThis.document = originalDocument
    globalThis.MutationObserver = originalMutationObserver
  })

  const field = element()
  const submit = element()
  const form = element()
  const history = element()
  const loading = element()
  const loadingText = element()
  const notice = element()
  const outcomes = []
  const root = { querySelectorAll: () => outcomes, querySelector: () => null, closest: () => null }
  const controller = Object.assign(new ChatComposerController(), {
    element: root,
    fieldTarget: field,
    formTarget: form,
    historyTarget: history,
    loadingTarget: loading,
    loadingTextTarget: loadingText,
    noticeTarget: notice,
    submitTarget: submit,
    hasLoadingTarget: true,
    hasLoadingTextTarget: true,
    hasSubmitTarget: true,
    hasFieldTarget: true,
    modeValue: mode,
    userLabelEnValue: "You",
    userLabelPtBrValue: "Você",
    thinkingEnValue: "Sabai is thinking...",
    thinkingPtBrValue: "Sabai está pensando...",
    transportErrorEnValue: "Check your connection and try again.",
    transportErrorPtBrValue: "Verifique sua conexão e tente novamente."
  })
  controller.connect()
  return { controller, field, submit, form, history, loading, loadingText, notice, outcomes }
}

test("chat labels follow clear social phrases and otherwise use the interface language", (t) => {
  const { controller } = setup(t)
  controller.element.lang = "pt-BR"
  controller.socialLocalesValue = { hello: "en", ola: "pt-BR", "thank you": "en", bye: "en", valeu: "pt-BR", tchau: "pt-BR" }
  assert.equal(controller.localeForQuestion("Hello!"), "en")
  assert.equal(controller.localeForQuestion("Thank you! Bye."), "en")
  assert.equal(controller.localeForQuestion("ok"), "pt-BR")
  controller.element.lang = "en"
  assert.equal(controller.localeForQuestion("Olá, Sabai!"), "pt-BR")
  assert.equal(controller.localeForQuestion("Valeu, tchau!"), "pt-BR")
})

test("Enter requests a native validated submit; Shift+Enter and IME composition remain untouched", (t) => {
  const { controller, form, field } = setup(t)
  const event = (options) => ({ target: field, key: "Enter", prevented: false, preventDefault() { this.prevented = true }, ...options })

  const shifted = event({ shiftKey: true })
  controller.submitOnEnter(shifted)
  assert.equal(shifted.prevented, false)
  assert.equal(form.requested, undefined)

  const composing = event({ isComposing: true })
  controller.submitOnEnter(composing)
  assert.equal(composing.prevented, false)

  const enter = event({ shiftKey: false, isComposing: false })
  controller.submitOnEnter(enter)
  assert.equal(enter.prevented, true)
  assert.equal(form.requested, true)
})

test("the assistant send arrow and Enter use one validated submission and share the pending guard", async (t) => {
  const template = await readFile(new URL("../../app/views/assistants/_compact_input.html.erb", import.meta.url), "utf8")
  assert.match(template, /class: "sabai-assistant-send"[\s\S]*?click->chat-composer#requestSubmit:prevent/)
  const { controller, form, field } = setup(t, "assistant")
  let requests = 0
  const enter = () => controller.submitOnEnter({ target: field, key: "Enter", preventDefault() {} })
  form.requestSubmit = () => {
    requests += 1
    controller.submit({ target: form, preventDefault() { assert.fail("duplicate submit") } })
  }

  controller.requestSubmit()
  enter()
  controller.clearPending()
  enter()
  controller.requestSubmit()
  assert.equal(requests, 2)
})

test("Turbo captures the original payload before the field clears and reconciles the optimistic message", (t) => {
  const { controller, field, submit, form, history, loading, loadingText, outcomes } = setup(t)
  field.value = "How does Sabai work?"
  globalThis.document.activeElement = field
  controller.submit({ target: form, preventDefault() { assert.fail("the first submit should proceed") } })
  const formSubmission = { formElement: form, body: { question: field.value } }

  assert.equal(history.children.length, 1)
  assert.equal(history.children[0].children[0].textContent, "How does Sabai work?")
  assert.equal(loading.hidden, false)
  assert.equal(loadingText.textContent, "Sabai is thinking...")
  assert.equal(field.readOnly, true)
  assert.equal(submit.disabled, true)

  let prevented = false
  controller.submit({ target: form, preventDefault() { prevented = true } })
  assert.equal(prevented, true)

  controller.start({ detail: { formSubmission } })
  assert.equal(formSubmission.body.question, "How does Sabai work?")
  assert.equal(field.value, "")

  outcomes.push({ dataset: { assistantOutcome: "answered" } })
  controller.reconcile()
  assert.equal(history.children.length, 0)
  assert.equal(loading.hidden, true)
  assert.equal(field.readOnly, false)
  assert.equal(submit.disabled, false)
})

test("assistant optimistic messages use the localized user label", (t) => {
  const { controller, field, form, history } = setup(t, "assistant")
  field.value = "Show my upcoming cleanings"
  controller.submit({ target: form, preventDefault() {} })

  assert.equal(history.children[0].children[0].className, "sabai-assistant-float__question")
  assert.equal(history.children[0].children[0].children[0].textContent, "You")
  assert.equal(history.children[0].children[0].children[2].textContent, "Show my upcoming cleanings")
})

test("blocked, limited, and final public outcomes remove temporary messages", (t) => {
  for (const state of ["blocked", "invalid", "outside", "no_match", "rate_limited", "finished"]) {
    const { controller, field, form, history, outcomes } = setup(t)
    field.value = "How does Sabai work?"
    controller.submit({ target: form, preventDefault() {} })
    outcomes.push({ dataset: { assistantOutcome: state } })
    controller.reconcile()
    assert.equal(history.children.length, 0, `${state} should discard the temporary message`)
    assert.equal(controller.pending, false)
  }
})

test("the final invitation can replace the composer while a submission is pending", (t) => {
  const { controller, field, form, history, loading, outcomes } = setup(t)
  field.value = "What should I do next?"
  controller.submit({ target: form, preventDefault() {} })
  controller.fieldTarget = undefined
  controller.submitTarget = undefined
  controller.hasFieldTarget = false
  controller.hasSubmitTarget = false
  outcomes.push({ dataset: { assistantOutcome: "answered" } })

  controller.reconcile()
  assert.equal(history.children.length, 0)
  assert.equal(loading.hidden, true)
  assert.equal(controller.pending, false)
})

test("a transport failure restores the question for retry and shows a local alert", (t) => {
  const { controller, field, form, history, loading, notice } = setup(t)
  field.value = "Can I clean properties?"
  controller.submit({ target: form, preventDefault() {} })
  const formSubmission = { formElement: form, stop() {} }
  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: { formSubmission } })

  assert.equal(history.children.length, 0)
  assert.equal(field.value, "Can I clean properties?")
  assert.equal(loading.hidden, true)
  assert.equal(controller.pending, false)
  assert.equal(notice.children[0].attributes.role, "alert")
  assert.match(notice.children[0].textContent, /connection/)
})

test("Turbo completion waits for asynchronous frame rendering before deciding the outcome", (t) => {
  const { controller, field, form, history, loading, outcomes } = setup(t)
  field.value = "How do I find a cleaner?"
  controller.submit({ target: form, preventDefault() {} })
  const formSubmission = { formElement: form }
  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: {
    formSubmission,
    fetchResponse: { contentType: "text/html", statusCode: 200 }
  } })

  assert.equal(controller.pending, true)
  assert.equal(loading.hidden, false)
  assert.ok(controller.finishTimer)

  outcomes.push({ dataset: { assistantOutcome: "answered" } })
  controller.reconcile()
  assert.equal(controller.pending, false)
  assert.equal(controller.finishTimer, null)
  assert.equal(history.children.length, 0)
  assert.equal(field.value, "")
})

test("navigation cleanup stops a request and removes unpersisted optimistic content", (t) => {
  const { controller, field, form, history, loading } = setup(t)
  field.value = "How does Sabai work?"
  controller.submit({ target: form, preventDefault() {} })
  let stopped = false
  controller.formSubmission = { stop() { stopped = true } }
  controller.cancel()

  assert.equal(stopped, true)
  assert.equal(history.children.length, 0)
  assert.equal(loading.hidden, true)
  assert.equal(field.readOnly, false)
  assert.equal(controller.pending, false)
})

test("a reply does not steal focus from workspace navigation or refocus a hidden panel", (t) => {
  const { controller, field, form, outcomes } = setup(t)
  field.value = "How does Sabai work?"
  globalThis.document.activeElement = field
  controller.submit({ target: form, preventDefault() {} })
  const submission = { formElement: form }
  controller.start({ detail: { formSubmission: submission } })
  const menuButton = element()
  globalThis.document.activeElement = menuButton
  outcomes.push({ dataset: { assistantOutcome: "answered" } })
  controller.reconcile()
  assert.equal(globalThis.document.activeElement, menuButton)

  field.value = "Another question"
  globalThis.document.activeElement = field
  controller.submit({ target: form, preventDefault() {} })
  controller.start({ detail: { formSubmission: submission } })
  const hiddenDialog = element()
  controller.element.querySelector = () => hiddenDialog
  globalThis.document.activeElement = globalThis.document.body
  outcomes.push({ dataset: { assistantOutcome: "data" } })
  controller.reconcile()
  assert.equal(globalThis.document.activeElement, globalThis.document.body)
})

test("a public authentication redirect leaves the frame and follows the existing workspace transition", (t) => {
  const { controller, field, form, history } = setup(t)
  const originalWindow = globalThis.window
  globalThis.window = { location: { href: "https://sabai.test/ask", origin: "https://sabai.test", assign(url) { this.destination = url } } }
  t.after(() => { globalThis.window = originalWindow })
  form.action = "/ask"
  field.value = "How does Sabai work?"
  controller.submit({ target: form, preventDefault() {} })
  const formSubmission = { formElement: form, stop() {} }
  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: {
    formSubmission,
    fetchResponse: { response: { redirected: true, url: "https://sabai.test/host/bookings" } }
  } })

  assert.equal(globalThis.window.location.destination, "https://sabai.test/host/bookings")
  assert.equal(history.children.length, 0)
  assert.equal(controller.pending, false)
})

test("an authenticated session redirect leaves the assistant frame for the sign-in page", (t) => {
  const { controller, field, form } = setup(t, "assistant")
  const originalWindow = globalThis.window
  globalThis.window = { location: { href: "https://sabai.test/assistant", origin: "https://sabai.test", assign(url) { this.destination = url } } }
  t.after(() => { globalThis.window = originalWindow })
  form.action = "/assistant"
  field.value = "How do I cancel a cleaning?"
  controller.submit({ target: form, preventDefault() {} })
  const formSubmission = { formElement: form, stop() {} }
  controller.start({ detail: { formSubmission } })
  controller.finish({ detail: {
    formSubmission,
    fetchResponse: { response: { redirected: true, url: "https://sabai.test/users/sign_in" } }
  } })

  assert.equal(globalThis.window.location.destination, "https://sabai.test/users/sign_in")
  assert.equal(controller.pending, false)
})

test("EN and PT-BR loading labels are present for the rendered locale", async () => {
  const english = await readFile(new URL("../../config/locales/sabai_chat.en.yml", import.meta.url), "utf8")
  const portuguese = await readFile(new URL("../../config/locales/sabai_chat.pt-BR.yml", import.meta.url), "utf8")
  assert.match(english, /thinking: "Sabai is thinking\.\.\."/)
  assert.match(portuguese, /thinking: "Sabai está pensando\.\.\."/)
})

test("Portuguese questions use the Portuguese loading and user labels", (t) => {
  const { controller, field, form, history, loadingText } = setup(t, "assistant")
  field.value = "Como encontro profissionais de limpeza?"
  controller.submit({ target: form, preventDefault() {} })

  assert.equal(loadingText.textContent, "Sabai está pensando...")
  assert.equal(history.children[0].children[0].children[0].textContent, "Você")
})

test("chat progress handling leaves normal Turbo Drive navigation enabled", async () => {
  const application = await readFile(new URL("../../app/javascript/application.js", import.meta.url), "utf8")
  const layout = await readFile(new URL("../../app/views/layouts/application.html.erb", import.meta.url), "utf8")
  const controllerSource = await readFile(new URL("../../app/javascript/controllers/chat_composer_controller.js", import.meta.url), "utf8")
  assert.match(application, /import "@hotwired\/turbo-rails"/)
  assert.match(layout, /javascript_importmap_tags/)
  assert.doesNotMatch(controllerSource, /Turbo\.config\.drive|Turbo\.setProgressBarDelay|turbo-progress-bar/)
})

test("the shared spinner opts out of animation for reduced motion", async () => {
  const stylesheet = await readFile(new URL("../../app/assets/stylesheets/pages/_booking_messages.scss", import.meta.url), "utf8")
  const landingStylesheet = await readFile(new URL("../../app/assets/stylesheets/pages/_home.scss", import.meta.url), "utf8")
  assert.match(stylesheet, /@media \(prefers-reduced-motion: reduce\)[\s\S]*?\.sabai-chat-spinner \{ animation: none; \}/)
  assert.match(landingStylesheet, /> \.sabai-chat-frame \{ margin-top: auto; \}/)
  assert.match(landingStylesheet, /#visitor_chat_form \{ margin-top: 0; \}/)
})
