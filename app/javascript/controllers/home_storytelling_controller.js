import { Controller } from "@hotwired/stimulus"

const DURATION = 17.5
const REDUCED_MOTION_TIME = 16.4

const clamp = (v, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v))
const lerp = (a, b, t) => a + (b - a) * t
const seg = (t, start, end) => clamp((t - start) / (end - start))

const easeOutCubic = (x) => 1 - Math.pow(1 - x, 3)
const easeInCubic = (x) => x * x * x
const easeInOutCubic = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2)
const easeInOutQuart = (x) => (x < 0.5 ? 8 * Math.pow(x, 4) : 1 - Math.pow(-2 * x + 2, 4) / 2)
const easeOutQuint = (x) => 1 - Math.pow(1 - x, 5)
const easeOutBack = (x, s = 1.6) => {
  const c3 = s + 1
  return 1 + c3 * Math.pow(x - 1, 3) + s * Math.pow(x - 1, 2)
}

export default class extends Controller {
  static values = {
    scheduleCountTemplate: { type: String, default: "{count} jobs" },
    routeCountTemplate: { type: String, default: "{count} / 3 jobs" }
  }

  connect() {
    this.rafId = null
    this.lastFrame = null
    this.currentTime = 0
    this.isVisible = true

    if (!this.cacheNodes()) return

    this.precomputeGeometry()
    this.setupMotionPreference()
    this.setupVisibilityObservers()

    if (this.reducedMotion) {
      this.render(REDUCED_MOTION_TIME)
    } else {
      this.render(0)
      this.syncPlayback()
    }
  }

  disconnect() {
    this.stopLoop()
    if (this.intersectionObserver) {
      this.intersectionObserver.disconnect()
      this.intersectionObserver = null
    }
    if (this.handleVisibilityChange) {
      document.removeEventListener("visibilitychange", this.handleVisibilityChange)
      this.handleVisibilityChange = null
    }
    if (this.motionQuery && this.handleMotionChange) {
      this.motionQuery.removeEventListener("change", this.handleMotionChange)
      this.motionQuery = null
      this.handleMotionChange = null
    }
  }

  node(id) {
    return this.element.querySelector(`#story-${id}`)
  }

  cacheNodes() {
    // Scene 1: Host Phone
    this.scenePhone = this.node("scene-phone")
    this.phoneBody = this.node("phone-body")
    this.phoneShadow = this.node("phone-shadow")
    this.calSelectedCell = this.node("cal-selected-cell")
    this.calBurst = this.node("cal-burst")
    this.phoneCta = this.node("phone-cta")
    this.ctaBurst = this.node("cta-burst")

    // Transition Bridge: Host -> Cleaner
    this.hostToCleanerBridge = this.node("host-to-cleaner-bridge")
    this.bridgeArc = this.node("bridge-arc")
    this.bridgeDot = this.node("bridge-dot")

    // Scene 2: Cleaner Phone (Opportunities -> Accept -> Organized Schedule)
    this.sceneCleanerPhone = this.node("scene-cleaner-phone")
    this.cleanerPhoneBody = this.node("cleaner-phone-body")
    this.cleanerPhoneShadow = this.node("cleaner-phone-shadow")
    this.cleanerAcceptWrap = this.node("cleaner-accept-wrap")
    this.cleanerAcceptBtn = this.node("cleaner-accept-btn")
    this.cleanerAcceptedBadge = this.node("cleaner-accepted-badge")
    this.cleanerAcceptBurst = this.node("cleaner-accept-burst")
    this.cleanerSchedCount = this.node("cleaner-sched-count")
    this.cleanerSlots = [this.node("sched-slot-1"), this.node("sched-slot-2"), this.node("sched-slot-3")]
    this.cleanerPortal = this.node("cleaner-portal")

    // Scenes 3 & 4: Cleaner's Working Day Map
    this.sceneMap = this.node("scene-map")
    this.mapCamera = this.node("map-camera")
    this.mapRouteBadge = this.node("map-route-badge")
    this.mapRouteCount = this.node("map-route-count")
    this.routePath = this.node("route-path")
    this.sabaiCar = this.node("sabai-car")
    this.carBody = this.node("car-body")
    this.carShadowGroup = this.node("car-shadow-group")

    this.stopNodes = [this.node("stop-node-1"), this.node("stop-node-2"), this.node("stop-node-3")]
    this.pins = [
      { wrap: this.node("pin-wrap-1"), navy: this.node("pin-navy-1"), check: this.node("pin-check-1"), burst: this.node("pin-burst-1"), x: 490, y: 160 },
      { wrap: this.node("pin-wrap-2"), navy: this.node("pin-navy-2"), check: this.node("pin-check-2"), burst: this.node("pin-burst-2"), x: 505, y: 488 },
      { wrap: this.node("pin-wrap-3"), navy: this.node("pin-navy-3"), check: this.node("pin-check-3"), burst: this.node("pin-burst-3"), x: 1210, y: 180 }
    ]

    // Scene 5: Dual Outcomes Cards
    this.sceneCards = this.node("scene-cards")
    this.outcomesHeader = this.node("outcomes-header")
    this.statusCards = [
      { card: this.node("status-card-1"), bar: this.node("card-bar-1"), check: this.node("card-check-1"), baseY: 162 },
      { card: this.node("status-card-2"), bar: this.node("card-bar-2"), check: this.node("card-check-2"), baseY: 384 },
      { card: this.node("status-card-3"), bar: this.node("card-bar-3"), check: this.node("card-check-3"), baseY: 606 }
    ]
    this.cardsBurst = this.node("cards-burst")

    // Scene 6: Interlocking Puzzle Pieces
    this.scenePuzzle = this.node("scene-puzzle")
    this.puzzleCluster = this.node("puzzle-cluster")
    this.puzzleGroundShadow = this.node("puzzle-ground-shadow")
    this.puzzleLeft = this.node("puzzle-piece-left")
    this.puzzleCenter = this.node("puzzle-piece-center")
    this.puzzleRight = this.node("puzzle-piece-right")
    this.puzzleBurst = this.node("puzzle-burst")
    this.puzzleLabels = Array.from(this.element.querySelectorAll(".story-puzzle-label"))

    // Scene 7: Brand Reveal
    this.sceneBrand = this.node("scene-brand")
    this.brandArcTR = this.node("brand-arc-tr")
    this.brandArcBL = this.node("brand-arc-bl")
    this.brandWordmark = this.node("brand-wordmark")
    this.brandTagline = this.node("brand-tagline")

    return Boolean(this.routePath && this.bridgeArc && this.scenePhone && this.sceneBrand)
  }

  precomputeGeometry() {
    this.totalRouteLen = this.routePath.getTotalLength()
    this.routePath.style.strokeDasharray = `${this.totalRouteLen}`
    this.routePath.style.strokeDashoffset = `${this.totalRouteLen}`

    this.bridgeLen = this.bridgeArc.getTotalLength()
    this.stop1Len = this.findClosestLength(520, 355)
    this.stop2Len = this.findClosestLength(505, 700)
    this.stop3Len = this.totalRouteLen
  }

  findClosestLength(targetX, targetY) {
    let bestLen = 0
    let bestDist = Infinity
    const steps = 600
    for (let i = 0; i <= steps; i += 1) {
      const len = (i / steps) * this.totalRouteLen
      const pt = this.routePath.getPointAtLength(len)
      const dx = pt.x - targetX
      const dy = pt.y - targetY
      const d = dx * dx + dy * dy
      if (d < bestDist) {
        bestDist = d
        bestLen = len
      }
    }
    return bestLen
  }

  setupMotionPreference() {
    this.motionQuery = window.matchMedia ? window.matchMedia("(prefers-reduced-motion: reduce)") : null
    this.reducedMotion = Boolean(this.motionQuery?.matches)
    if (!this.motionQuery?.addEventListener) return

    this.handleMotionChange = (event) => {
      this.reducedMotion = event.matches
      if (this.reducedMotion) {
        this.stopLoop()
        this.render(REDUCED_MOTION_TIME)
      } else {
        this.syncPlayback()
      }
    }
    this.motionQuery.addEventListener("change", this.handleMotionChange)
  }

  setupVisibilityObservers() {
    this.handleVisibilityChange = () => this.syncPlayback()
    document.addEventListener("visibilitychange", this.handleVisibilityChange)

    if ("IntersectionObserver" in window) {
      this.intersectionObserver = new IntersectionObserver(
        (entries) => {
          this.isVisible = entries.some((entry) => entry.isIntersecting)
          this.syncPlayback()
        },
        { threshold: 0.05 }
      )
      this.intersectionObserver.observe(this.element)
    }
  }

  shouldPlay() {
    return !this.reducedMotion && this.isVisible && !document.hidden
  }

  syncPlayback() {
    if (this.shouldPlay()) {
      this.startLoop()
    } else {
      this.stopLoop()
    }
  }

  startLoop() {
    if (this.rafId !== null) return
    this.lastFrame = null
    this.rafId = requestAnimationFrame((timestamp) => this.tick(timestamp))
  }

  stopLoop() {
    if (this.rafId !== null) {
      cancelAnimationFrame(this.rafId)
      this.rafId = null
    }
    this.lastFrame = null
  }

  tick(timestamp) {
    this.rafId = null
    if (!this.shouldPlay()) return

    if (this.lastFrame === null) this.lastFrame = timestamp
    const dt = Math.min(0.05, (timestamp - this.lastFrame) / 1000)
    this.lastFrame = timestamp

    this.render(this.currentTime + dt)
    this.rafId = requestAnimationFrame((nextTimestamp) => this.tick(nextTimestamp))
  }

  render(t) {
    this.currentTime = ((t % DURATION) + DURATION) % DURATION
    this.renderHostPhone(this.currentTime)
    this.renderCleanerPhone(this.currentTime)
    this.renderMapAndRoute(this.currentTime)
    this.renderStatusCards(this.currentTime)
    this.renderPuzzle(this.currentTime)
    this.renderBrand(this.currentTime)
  }

  // --- Scene 1: Host Perspective (0.00 .. 2.65s) ---
  renderHostPhone(t) {
    if (t >= 2.70) {
      this.scenePhone.setAttribute("opacity", "0")
      this.hostToCleanerBridge.setAttribute("opacity", "0")
      return
    }

    const enter = easeOutBack(seg(t, 0.0, 0.68), 1.15)
    const floatY = Math.sin(t * 2.4) * 4.5 * seg(t, 0.45, 0.85)
    const slideOut = easeInOutCubic(seg(t, 1.98, 2.62))

    const xOffset = lerp(0, -240, slideOut)
    const yOffset = lerp(85, 0, enter) + floatY
    const scale = lerp(0.86, 1.0, enter) * lerp(1.0, 0.90, slideOut)
    const rot = lerp(-9, -5.5, enter) - slideOut * 4
    const opacity = clamp(seg(t, 0.0, 0.24)) * (1 - seg(t, 2.15, 2.62))

    this.scenePhone.setAttribute("opacity", opacity.toFixed(4))
    this.phoneBody.setAttribute(
      "transform",
      `translate(${xOffset.toFixed(2)}, ${yOffset.toFixed(2)}) rotate(${rot.toFixed(2)}) scale(${scale.toFixed(4)})`
    )
    this.phoneShadow.setAttribute("opacity", (0.14 * (1 - slideOut)).toFixed(4))
    this.phoneShadow.setAttribute("cx", (-4 + xOffset * 0.7).toFixed(1))
    this.phoneShadow.setAttribute("rx", (195 * lerp(0.84, 1, enter)).toFixed(1))

    // Calendar date selection
    const calPop = easeOutBack(seg(t, 0.75, 1.08), 1.8)
    this.calSelectedCell.setAttribute("opacity", seg(t, 0.75, 0.90).toFixed(3))
    this.calSelectedCell.setAttribute(
      "transform",
      `translate(18, 17.5) scale(${lerp(0.4, 1, calPop).toFixed(3)}) translate(-18, -17.5)`
    )

    const calBurstT = seg(t, 0.85, 1.38)
    const calBurstOp = calBurstT > 0 && calBurstT < 1 ? Math.sin(calBurstT * Math.PI) : 0
    this.calBurst.setAttribute("opacity", calBurstOp.toFixed(3))
    this.calBurst.setAttribute("transform", `translate(${(calBurstT * 6).toFixed(1)}, ${(-calBurstT * 4).toFixed(1)})`)

    // Tactile CTA button press + burst
    let ctaScale = 1.0
    if (t >= 1.40 && t < 1.60) {
      ctaScale = lerp(1.0, 0.93, easeOutCubic(seg(t, 1.40, 1.60)))
    } else if (t >= 1.60 && t < 1.90) {
      ctaScale = lerp(0.93, 1.0, easeOutBack(seg(t, 1.60, 1.90), 1.9))
    }
    this.phoneCta.setAttribute("transform", `translate(0, 210) scale(${ctaScale.toFixed(4)})`)

    const ctaBurstT = seg(t, 1.54, 2.04)
    const ctaBurstOp = ctaBurstT > 0 && ctaBurstT < 1 ? Math.sin(ctaBurstT * Math.PI) : 0
    this.ctaBurst.setAttribute("opacity", ctaBurstOp.toFixed(3))
    this.ctaBurst.setAttribute("transform", `translate(${(ctaBurstT * 10).toFixed(1)}, ${(-ctaBurstT * 8).toFixed(1)})`)

    // Subtle dispatch signal traveling from Host phone to Cleaner phone
    const bridgeT = seg(t, 1.95, 2.66)
    if (bridgeT > 0 && bridgeT < 1) {
      const bOp = Math.sin(bridgeT * Math.PI) * 0.85
      this.hostToCleanerBridge.setAttribute("opacity", bOp.toFixed(3))
      const bPt = this.bridgeArc.getPointAtLength(easeInOutCubic(bridgeT) * this.bridgeLen)
      this.bridgeDot.setAttribute("cx", bPt.x.toFixed(1))
      this.bridgeDot.setAttribute("cy", bPt.y.toFixed(1))
    } else {
      this.hostToCleanerBridge.setAttribute("opacity", "0")
    }
  }

  // --- Scene 2: Cleaner Perspective (2.25 .. 5.75s) ---
  renderCleanerPhone(t) {
    if (t < 2.15 || t > 5.82) {
      this.sceneCleanerPhone.setAttribute("opacity", "0")
      return
    }

    const enter = easeOutBack(seg(t, 2.22, 2.95), 1.1)
    const floatY = Math.sin((t - 2.2) * 2.4) * 4.2 * seg(t, 2.8, 3.2)
    const exit = easeInOutQuart(seg(t, 5.12, 5.74))

    const xOffset = lerp(240, 0, enter)
    const yOffset = lerp(28, 0, enter) + floatY - exit * 40
    const scale = lerp(0.90, 1.0, enter) * lerp(1.0, 1.28, exit)
    const rot = lerp(9, 5.5, enter) - exit * 4
    const opacity = clamp(seg(t, 2.22, 2.62)) * (1 - seg(t, 5.32, 5.72))

    this.sceneCleanerPhone.setAttribute("opacity", opacity.toFixed(4))
    this.cleanerPhoneBody.setAttribute(
      "transform",
      `translate(${xOffset.toFixed(2)}, ${yOffset.toFixed(2)}) rotate(${rot.toFixed(2)}) scale(${scale.toFixed(4)})`
    )
    this.cleanerPhoneShadow.setAttribute("opacity", (0.14 * (1 - exit)).toFixed(4))
    this.cleanerPhoneShadow.setAttribute("cx", (6 + xOffset * 0.7).toFixed(1))

    // Tactile "Accept" tap -> morph into green "Accepted" badge (t = 3.25 .. 3.72)
    let acceptScale = 1.0
    if (t >= 3.25 && t < 3.43) {
      acceptScale = lerp(1.0, 0.90, easeOutCubic(seg(t, 3.25, 3.43)))
    } else if (t >= 3.43 && t < 3.74) {
      acceptScale = lerp(0.90, 1.0, easeOutBack(seg(t, 3.43, 3.74), 1.9))
    }
    this.cleanerAcceptWrap.setAttribute("transform", `translate(76, 0) scale(${acceptScale.toFixed(4)})`)

    const acceptedFlip = seg(t, 3.42, 3.60)
    this.cleanerAcceptBtn.setAttribute("opacity", (1 - acceptedFlip).toFixed(3))
    this.cleanerAcceptedBadge.setAttribute("opacity", acceptedFlip.toFixed(3))

    const acceptBurstT = seg(t, 3.46, 3.98)
    const acceptBurstOp = acceptBurstT > 0 && acceptBurstT < 1 ? Math.sin(acceptBurstT * Math.PI) : 0
    this.cleanerAcceptBurst.setAttribute("opacity", acceptBurstOp.toFixed(3))
    this.cleanerAcceptBurst.setAttribute(
      "transform",
      `translate(${(acceptBurstT * 7).toFixed(1)}, ${(-acceptBurstT * 6).toFixed(1)})`
    )

    // Organized schedule slots animate cleanly into place after accepting
    const slotBaseY = [86, 152, 218]
    const slotStarts = [3.62, 3.92, 4.18]
    let confirmedSlots = 0
    this.cleanerSlots.forEach((slotEl, idx) => {
      const sT = seg(t, slotStarts[idx], slotStarts[idx] + 0.44)
      if (sT > 0.25) confirmedSlots += 1
      const eased = easeOutBack(sT, 1.25)
      const slideY = lerp(22, 0, eased)
      slotEl.setAttribute("opacity", clamp(sT * 2.2).toFixed(3))
      slotEl.setAttribute("transform", `translate(0, ${(slotBaseY[idx] + slideY).toFixed(2)})`)
    })
    this.cleanerSchedCount.textContent = this.formatCount(this.scheduleCountTemplateValue, Math.max(2, confirmedSlots))

    // Smooth portal expansion from cleaner's organized schedule into the Map
    const portalT = easeInOutCubic(seg(t, 5.04, 5.64))
    this.cleanerPortal.setAttribute(
      "opacity",
      (portalT > 0 ? clamp(portalT * 1.4) * (1 - seg(t, 5.48, 5.75)) : 0).toFixed(3)
    )
    this.cleanerPortal.setAttribute("r", lerp(24, 1150, portalT).toFixed(1))
  }

  // --- Scenes 3 & 4: Cleaner's Working Day Map & Route (5.30 .. 11.72s) ---
  renderMapAndRoute(t) {
    const mt = t - 3.25
    if (mt < 2.05 || mt > 8.48) {
      this.sceneMap.setAttribute("opacity", "0")
      return
    }

    const fadeIn = easeOutCubic(seg(mt, 2.08, 2.55))
    const fadeOut = 1 - easeInOutCubic(seg(mt, 7.98, 8.45))
    this.sceneMap.setAttribute("opacity", (fadeIn * fadeOut).toFixed(4))

    // Floating workday pill subtle entrance
    const badgeIn = easeOutCubic(seg(mt, 2.45, 2.95))
    this.mapRouteBadge.setAttribute("opacity", badgeIn.toFixed(3))
    this.mapRouteBadge.setAttribute("transform", `translate(42, ${lerp(20, 36, badgeIn).toFixed(1)})`)

    // Exact vehicle progress along curved street spline
    let currentLen = 0
    if (mt < 2.70) {
      currentLen = 0
    } else if (mt < 4.55) {
      currentLen = lerp(0, this.stop1Len, easeInOutCubic(seg(mt, 2.70, 4.55)))
    } else if (mt < 4.92) {
      currentLen = this.stop1Len
    } else if (mt < 6.12) {
      currentLen = lerp(this.stop1Len, this.stop2Len, easeInOutCubic(seg(mt, 4.92, 6.12)))
    } else if (mt < 6.45) {
      currentLen = this.stop2Len
    } else if (mt < 7.62) {
      currentLen = lerp(this.stop2Len, this.stop3Len, easeInOutCubic(seg(mt, 6.45, 7.62)))
    } else {
      currentLen = this.stop3Len
    }

    this.routePath.style.strokeDashoffset = `${(this.totalRouteLen - currentLen).toFixed(2)}`

    const pt = this.routePath.getPointAtLength(currentLen)
    const delta = 3
    const pPrev = this.routePath.getPointAtLength(Math.max(0, currentLen - delta))
    const pNext = this.routePath.getPointAtLength(Math.min(this.totalRouteLen, currentLen + delta))
    const angleDeg = (Math.atan2(pNext.y - pPrev.y, pNext.x - pPrev.x) * 180) / Math.PI

    const carFade = easeOutCubic(seg(mt, 2.52, 2.86))
    const carScale = lerp(0.75, 1.0, easeOutBack(seg(mt, 2.52, 2.95), 1.4))
    this.sabaiCar.setAttribute("opacity", carFade.toFixed(3))
    this.sabaiCar.setAttribute("transform", `translate(${pt.x.toFixed(2)}, ${pt.y.toFixed(2)}) scale(${carScale.toFixed(3)})`)
    this.carBody.setAttribute("transform", `rotate(${angleDeg.toFixed(2)})`)
    this.carShadowGroup.setAttribute("transform", `translate(4, 9) rotate(${angleDeg.toFixed(2)})`)

    // Smooth Cinematic Virtual Camera
    const introPullback = easeOutQuint(seg(mt, 2.10, 3.10))
    let camScale = lerp(1.36, 1.04, introPullback)
    let focusX = lerp(800, 740, introPullback)
    let focusY = lerp(520, 465, introPullback)

    if (mt >= 3.10 && mt < 5.10) {
      const p = easeInOutCubic(seg(mt, 3.10, 4.70))
      camScale = lerp(1.04, 1.13, p)
      focusX = lerp(740, 620, p)
      focusY = lerp(465, 365, p)
    } else if (mt >= 5.10 && mt < 6.50) {
      const p = easeInOutCubic(seg(mt, 5.10, 6.20))
      camScale = lerp(1.13, 1.12, p)
      focusX = lerp(620, 610, p)
      focusY = lerp(365, 520, p)
    } else if (mt >= 6.50 && mt < 7.75) {
      const p = easeInOutCubic(seg(mt, 6.50, 7.65))
      camScale = lerp(1.12, 1.10, p)
      focusX = lerp(610, 960, p)
      focusY = lerp(520, 405, p)
    } else if (mt >= 7.75) {
      const p = easeInOutCubic(seg(mt, 7.75, 8.38))
      camScale = lerp(1.10, 1.00, p)
      focusX = lerp(960, 800, p)
      focusY = lerp(405, 450, p)
    }

    const tx = 800 - focusX * camScale
    const ty = 450 - focusY * camScale
    this.mapCamera.setAttribute("transform", `translate(${tx.toFixed(2)}, ${ty.toFixed(2)}) scale(${camScale.toFixed(4)})`)

    // Stop Waypoint Dots & Pin-to-Checkmark Transforms
    const triggerTimes = [4.48, 6.04, 7.52]
    const stopCoords = [
      [520, 355],
      [505, 700],
      [1165, 395]
    ]
    let completedCount = 0
    triggerTimes.forEach((triggerAt, idx) => {
      if (mt >= triggerAt + 0.16) completedCount += 1

      const nodeT = seg(mt, triggerAt - 0.08, triggerAt + 0.24)
      const nodeScale = nodeT > 0 ? easeOutBack(nodeT, 1.8) : 0
      this.stopNodes[idx].setAttribute("opacity", nodeT > 0 ? "1" : "0")
      this.stopNodes[idx].setAttribute(
        "transform",
        `translate(${stopCoords[idx][0]}, ${stopCoords[idx][1]}) scale(${nodeScale.toFixed(3)})`
      )

      const pin = this.pins[idx]
      const pinEntry = easeOutBack(seg(mt, 2.35 + idx * 0.14, 2.90 + idx * 0.14), 1.5)
      const bob = Math.sin(mt * 3.1 + idx * 1.9) * 4
      const flip = seg(mt, triggerAt, triggerAt + 0.36)

      pin.wrap.setAttribute(
        "transform",
        `translate(${pin.x}, ${(pin.y + bob).toFixed(2)}) scale(${pinEntry.toFixed(3)})`
      )

      if (flip <= 0) {
        pin.navy.setAttribute("opacity", "1")
        pin.navy.setAttribute("transform", "scale(1)")
        pin.check.setAttribute("opacity", "0")
        pin.burst.setAttribute("opacity", "0")
      } else if (flip < 0.45) {
        const s = lerp(1, 0.1, easeInCubic(flip / 0.45))
        pin.navy.setAttribute("opacity", "1")
        pin.navy.setAttribute("transform", `scale(${s.toFixed(3)}, 1)`)
        pin.check.setAttribute("opacity", "0")
        pin.burst.setAttribute("opacity", "0")
      } else {
        const s = easeOutBack((flip - 0.45) / 0.55, 1.7)
        pin.navy.setAttribute("opacity", "0")
        pin.check.setAttribute("opacity", "1")
        pin.check.setAttribute(
          "transform",
          `scale(${s.toFixed(3)}, ${lerp(0.88, 1, clamp((flip - 0.45) / 0.55)).toFixed(3)})`
        )

        const bT = seg(mt, triggerAt + 0.16, triggerAt + 0.68)
        const bOp = bT > 0 && bT < 1 ? Math.sin(bT * Math.PI) : 0
        pin.burst.setAttribute("opacity", bOp.toFixed(3))
        pin.burst.setAttribute("transform", `scale(${lerp(0.85, 1.18, bT).toFixed(3)})`)
      }
    })

    this.mapRouteCount.textContent = this.formatCount(this.routeCountTemplateValue, completedCount)
  }

  formatCount(template, count) {
    return template.replace("{count}", count)
  }

  // --- Scene 5: Dual Outcomes Status Cards (11.30 .. 13.95s) ---
  renderStatusCards(t) {
    const ct = t - 3.25
    if (ct < 8.05 || ct > 10.75) {
      this.sceneCards.setAttribute("opacity", "0")
      return
    }

    const fadeIn = easeOutCubic(seg(ct, 8.08, 8.46))
    const converge = easeInOutQuart(seg(ct, 10.18, 10.68))
    const fadeOut = 1 - seg(ct, 10.34, 10.70)
    this.sceneCards.setAttribute("opacity", (fadeIn * fadeOut).toFixed(4))

    const headerIn = easeOutCubic(seg(ct, 8.18, 8.65))
    this.outcomesHeader.setAttribute("opacity", (headerIn * (1 - converge)).toFixed(3))
    this.outcomesHeader.setAttribute("transform", `translate(800, ${lerp(72, 92, headerIn).toFixed(1)})`)

    this.statusCards.forEach((item, idx) => {
      const start = 8.22 + idx * 0.15
      const enter = easeOutBack(seg(ct, start, start + 0.52), 1.2)
      const slideX = lerp(90, 0, enter)
      const targetCenterY = 384
      const y = lerp(item.baseY, targetCenterY, converge)
      const scale = lerp(0.92, 1.0, enter) * lerp(1.0, 0.72, converge)
      const cardOp = clamp(seg(ct, start, start + 0.22))

      item.card.setAttribute("opacity", cardOp.toFixed(3))
      item.card.setAttribute(
        "transform",
        `translate(${(450 + slideX + (1 - scale) * 350).toFixed(2)}, ${(y + (1 - scale) * 75).toFixed(2)}) scale(${scale.toFixed(4)})`
      )

      const barT = easeInOutCubic(seg(ct, start + 0.22, start + 0.82))
      item.bar.setAttribute("width", (320 * barT).toFixed(1))

      const checkT = seg(ct, start + 0.62, start + 0.98)
      const checkScale = checkT > 0 ? easeOutBack(checkT, 1.9) : 0
      item.check.setAttribute("opacity", checkT > 0 ? "1" : "0")
      item.check.setAttribute("transform", `translate(626, 75) scale(${checkScale.toFixed(3)})`)
    })

    const bT = seg(ct, 9.32, 10.02)
    const bOp = bT > 0 && bT < 1 ? Math.sin(bT * Math.PI) : 0
    this.cardsBurst.setAttribute("opacity", bOp.toFixed(3))
    this.cardsBurst.setAttribute("transform", `translate(${(bT * 8).toFixed(1)}, ${(-bT * 8).toFixed(1)})`)
  }

  // --- Scene 6: Interlocking Puzzle Pieces (13.60 .. 15.65s) ---
  renderPuzzle(t) {
    const pt = t - 3.38
    if (pt < 10.22 || pt > 12.28) {
      this.scenePuzzle.setAttribute("opacity", "0")
      return
    }

    const fadeIn = easeOutCubic(seg(pt, 10.24, 10.58))
    const expandOut = easeInOutQuart(seg(pt, 11.78, 12.24))
    const fadeOut = 1 - seg(pt, 11.92, 12.24)
    this.scenePuzzle.setAttribute("opacity", (fadeIn * fadeOut).toFixed(4))

    const lockLeft = easeOutBack(seg(pt, 10.35, 11.28), 1.35)
    const lockCenter = easeOutBack(seg(pt, 10.48, 11.34), 1.45)
    const lockRight = easeOutBack(seg(pt, 10.40, 11.30), 1.35)

    const lx = lerp(-155, 0, lockLeft)
    const ly = lerp(-24, 0, lockLeft)
    const lRot = lerp(-11, 0, lockLeft)

    const cx = 0
    const cy = lerp(135, 0, lockCenter)
    const cRot = lerp(8, 0, lockCenter)

    const rx = lerp(165, 0, lockRight)
    const ry = lerp(-26, 0, lockRight)
    const rRot = lerp(12, 0, lockRight)

    this.puzzleLeft.setAttribute("transform", `translate(${lx.toFixed(2)}, ${ly.toFixed(2)}) rotate(${lRot.toFixed(2)})`)
    this.puzzleCenter.setAttribute("transform", `translate(${cx.toFixed(2)}, ${cy.toFixed(2)}) rotate(${cRot.toFixed(2)})`)
    this.puzzleRight.setAttribute("transform", `translate(${rx.toFixed(2)}, ${ry.toFixed(2)}) rotate(${rRot.toFixed(2)})`)

    // Fade piece labels gracefully before pieces expand into brand reveal
    const labelOp = clamp(seg(pt, 10.55, 10.95)) * (1 - seg(pt, 11.72, 11.98))
    this.puzzleLabels.forEach((lbl) => lbl.setAttribute("opacity", labelOp.toFixed(3)))

    const pulseT = seg(pt, 11.28, 11.62)
    const pulse = 1 + Math.sin(pulseT * Math.PI) * 0.045
    const clusterScale = pulse * lerp(1.0, 1.32, expandOut)
    this.puzzleCluster.setAttribute("transform", `translate(800, 430) scale(${clusterScale.toFixed(4)})`)

    this.puzzleGroundShadow.setAttribute("rx", lerp(275, 225, lockCenter).toFixed(1))
    this.puzzleGroundShadow.setAttribute("opacity", (0.16 * (1 - expandOut)).toFixed(3))

    const burstT = seg(pt, 11.24, 11.82)
    const burstOp = burstT > 0 && burstT < 1 ? Math.sin(burstT * Math.PI) : 0
    this.puzzleBurst.setAttribute("opacity", burstOp.toFixed(3))
    this.puzzleBurst.setAttribute("transform", `translate(${(burstT * 10).toFixed(1)}, ${(-burstT * 10).toFixed(1)})`)
  }

  // --- Scene 7: Brand Reveal (15.20 .. 17.50s) ---
  renderBrand(t) {
    if (t < 15.22) {
      this.sceneBrand.setAttribute("opacity", "0")
      return
    }

    const fadeIn = easeOutCubic(seg(t, 15.24, 15.62))
    const loopFadeOut = 1 - easeInOutCubic(seg(t, 17.12, 17.50))
    this.sceneBrand.setAttribute("opacity", (fadeIn * loopFadeOut).toFixed(4))

    const arcT = easeOutQuint(seg(t, 15.26, 16.02))
    this.brandArcTR.setAttribute("transform", `translate(${lerp(180, 0, arcT).toFixed(2)}, ${lerp(-140, 0, arcT).toFixed(2)})`)
    this.brandArcBL.setAttribute("transform", `translate(${lerp(-180, 0, arcT).toFixed(2)}, ${lerp(140, 0, arcT).toFixed(2)})`)

    const wordT = easeOutBack(seg(t, 15.42, 16.08), 1.15)
    const wordOp = clamp(seg(t, 15.42, 15.74))
    this.brandWordmark.setAttribute("opacity", wordOp.toFixed(3))
    this.brandWordmark.setAttribute(
      "transform",
      `translate(0, ${lerp(36, 0, wordT).toFixed(2)}) scale(${lerp(0.9, 1.0, wordT).toFixed(4)})`
    )

    const tagT = easeOutCubic(seg(t, 15.72, 16.28))
    this.brandTagline.setAttribute("opacity", tagT.toFixed(3))
    this.brandTagline.setAttribute("transform", `translate(0, ${lerp(22, 0, tagT).toFixed(2)})`)
  }
}
