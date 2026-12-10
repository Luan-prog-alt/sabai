import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = await readFile(new URL("../../app/javascript/controllers/workspace_controller.js", import.meta.url), "utf8")
const { default: WorkspaceController } = await import(
  "data:text/javascript," + encodeURIComponent(source.replace(
    'import { Controller } from "@hotwired/stimulus"', "class Controller {}"
  ))
)

function element(section) {
  const attributes = new Map()
  return {
    dataset: { workspaceSection: section },
    getAttribute: (key) => attributes.get(key),
    setAttribute: (key, value) => attributes.set(key, value),
    removeAttribute: (key) => attributes.delete(key),
    focus() { this.focused = true }
  }
}

function sidebarFixture(section) {
  const overview = element("overview")
  const item = element(section)
  const menu = element()
  const sidebar = { querySelectorAll: () => [overview, item], querySelector: () => menu }
  return { overview, item, menu, sidebar }
}

function workspace(t, visitId = "visit-1") {
  const previous = { window: globalThis.window, history: globalThis.history }
  globalThis.window = { location: { hash: "" } }
  globalThis.history = { state: { turbo: { restorationIdentifier: visitId } } }
  t.after(() => Object.assign(globalThis, previous))
  return controllerFor("overview")
}

function controllerFor(section, sidebar = null) {
  const controller = new WorkspaceController()
  Object.assign(controller, {
    element: { isConnected: true },
    sectionValue: section,
    hasContentTarget: true,
    contentTarget: { scrollTop: 250, focus() {} },
    sidebarTarget: sidebar,
    hasSidebarTarget: !!sidebar
  })
  return controller
}

test("Turbo connect and handlers tolerate a missing sidebar and synchronize when the target arrives", (t) => {
  const controller = workspace(t)
  assert.doesNotThrow(() => controller.connect())
  assert.doesNotThrow(() => controller.visit({ type: "turbo:load" }))
  assert.doesNotThrow(() => controller.rememberScroll())
  assert.doesNotThrow(() => controller.closeMenu({ type: "keydown" }))

  const { sidebar, overview, menu } = sidebarFixture("properties")
  menu.setAttribute("aria-expanded", "true")
  controller.sidebarTarget = sidebar
  controller.hasSidebarTarget = true
  controller.sidebarTargetConnected()
  assert.equal(overview.getAttribute("aria-current"), "page")
  assert.equal(menu.getAttribute("aria-expanded"), "false")
  assert.equal(controller.contentTarget.scrollTop, 0)

  menu.setAttribute("aria-expanded", "true")
  controller.closeMenu({ type: "keydown" })
  assert.equal(menu.focused, true)
  controller.disconnect()
  controller.element.isConnected = false
  assert.doesNotThrow(() => controller.rememberScroll())
})

test("restores scroll for the same permanent sidebar and isolates menus between roles", (t) => {
  const first = workspace(t)
  const host = sidebarFixture("properties")
  first.sidebarTarget = host.sidebar
  first.hasSidebarTarget = true
  first.connect()
  first.contentTarget.scrollTop = 720
  first.rememberScroll()
  first.disconnect()

  const hostRestored = controllerFor("properties", host.sidebar)
  hostRestored.connect()
  assert.equal(hostRestored.contentTarget.scrollTop, 720)
  assert.equal(host.item.getAttribute("aria-current"), "page")
  assert.equal(host.overview.getAttribute("aria-current"), undefined)

  const cleaner = sidebarFixture("find_jobs")
  const cleanerController = controllerFor("find_jobs", cleaner.sidebar)
  cleanerController.connect()
  assert.equal(cleanerController.contentTarget.scrollTop, 0)
  assert.equal(cleaner.item.getAttribute("aria-current"), "page")
  assert.equal(host.item.getAttribute("aria-current"), "page")
})
