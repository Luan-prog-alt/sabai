import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/assistant_panel_controller.js", import.meta.url), "utf8")
const { default: AssistantPanelController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

test("opening moves focus into the panel, minimizing keeps the draft, and closing clears it", () => {
  let focused
  const element = () => ({ focus() { focused = this } })
  const launcher = { ...element(), setAttribute(name, value) { this[name] = value } }
  const title = element()
  const field = { ...element(), value: "Draft question" }
  const panel = { hidden: true }
  const controller = Object.assign(new AssistantPanelController(), {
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
