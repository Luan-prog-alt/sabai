import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

// Exercise the real controller without requiring a browser or an extra JS dependency.
const source = await readFile(
  new URL("../../app/javascript/controllers/message_composer_controller.js", import.meta.url), "utf8"
)
const { default: MessageComposerController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function morph(draft, sentBefore, sentAfter) {
  const controller = new MessageComposerController()
  controller.element = { value: draft }
  controller.sentValue = sentBefore
  const event = {
    prevented: false,
    detail: { newElement: { dataset: { messageComposerSentValue: String(sentAfter) } } },
    preventDefault() { this.prevented = true }
  }
  controller.keepDraft(event)
  return event.prevented
}

test("keeps the draft when the page refreshes because the other person wrote", () => {
  assert.equal(morph("half typed", 2, 2), true)
})

test("lets the box come back empty after the message was accepted", () => {
  assert.equal(morph("sent text", 2, 3), false)
})

test("does not interfere when there is no draft", () => {
  assert.equal(morph("", 2, 2), false)
})
