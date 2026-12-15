import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"
import { runInNewContext } from "node:vm"

async function errorPage(code, reduced = false) {
  const html = await readFile(new URL(`../../public/${code}.html`, import.meta.url), "utf8")
  const script = html.match(/<script>([\s\S]*?)<\/script>/)[1]
  const timers = new Map()
  let timerId = 0

  const element = () => {
    const listeners = {}
    return {
      dataset: {}, style: {}, attributes: {}, hidden: true, textContent: "",
      hovered: false, focused: false,
      matches: function (selector) {
        return (selector.includes(":hover") && this.hovered) || (selector.includes(":focus") && this.focused)
      },
      setAttribute(name, value) { this.attributes[name] = value },
      addEventListener(name, listener) { listeners[name] = listener },
      fire(name, event = {}) { listeners[name](event) }
    }
  }
  const mascot = element()
  const paths = { ".iris": element(), ".lid": element(), ".shine": element() }
  mascot.querySelector = (selector) => paths[selector]
  mascot.dataset.state = code === 404 ? "confused" : "worried"
  const nodes = { ".mascot": mascot, "#home": element(), "#retry": element(), "#status": element() }
  const window = Object.assign(element(), { matchMedia: () => ({ matches: reduced }) })
  runInNewContext(script, {
    document: { querySelector: (selector) => nodes[selector] },
    window,
    setTimeout(fn, delay) {
      timerId += 1
      timers.set(timerId, { fn, delay })
      return timerId
    },
    clearTimeout: (id) => timers.delete(id)
  })
  return { nodes, mascot, paths, timers, window }
}

test("404 is confused at rest, curious on hover and relieved when the home link receives focus", async () => {
  const { nodes, mascot, paths } = await errorPage(404)
  assert.equal(mascot.dataset.state, "confused")
  mascot.hovered = true
  mascot.fire("pointerenter")
  assert.equal(mascot.dataset.state, "hover")
  mascot.hovered = false
  mascot.fire("pointerleave")
  assert.equal(mascot.dataset.state, "confused")

  const home = nodes["#home"]
  home.focused = true
  home.fire("focus")
  assert.equal(mascot.dataset.state, "relieved")
  assert.equal(paths[".iris"].attributes.opacity, "0")
  home.focused = false
  home.fire("blur")
  assert.equal(mascot.dataset.state, "confused")
  home.fire("click")
  assert.equal(mascot.dataset.state, "relieved")
})

test("500 settles after V4's 850 ms and leaves retry to the browser link", async () => {
  const { nodes, mascot, timers, window } = await errorPage(500)
  assert.equal(mascot.dataset.state, "surprised")
  const [id, reaction] = timers.entries().next().value
  assert.equal(reaction.delay, 850)
  timers.delete(id)
  reaction.fn()
  assert.equal(mascot.dataset.state, "worried")
  nodes["#retry"].fire("click", { preventDefault() { assert.fail("retry should follow the native link") } })
  assert.equal(mascot.dataset.state, "thinking")
  assert.equal(nodes["#status"].textContent, "Trying again…")
  assert.equal(timers.size, 0)

  window.fire("pagehide")
  assert.equal(timers.size, 0)
  window.fire("pageshow", { persisted: true })
  assert.equal(mascot.dataset.state, "surprised")
  nodes["#home"].fire("click")
  assert.equal(mascot.dataset.state, "relieved")
  assert.equal(timers.size, 0)
})

test("500 has a stable worried pose and no reaction timer under reduced motion", async () => {
  const { mascot, timers } = await errorPage(500, true)
  assert.equal(mascot.dataset.state, "worried")
  assert.equal(timers.size, 0)
})
