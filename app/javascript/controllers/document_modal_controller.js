import { Controller } from "@hotwired/stimulus"

const MOBILE_BREAKPOINT_PX = 768
const CLOSE_DISTANCE_RATIO = 0.25
const CLOSE_VELOCITY_PX_MS = 0.45
const MIN_FLICK_DISTANCE_PX = 24
const UPWARD_RESISTANCE = 0.16
const MAX_EXIT_DURATION_MS = 320
const EXIT_DURATION_RANGE_MS = 90
const DESKTOP_EXIT_DURATION_MS = 160
const SNAP_BACK_DURATION_MS = 300
const EXIT_EASING = "cubic-bezier(0.32, 0.72, 0, 1)"
const SNAP_EASING = "cubic-bezier(0.22, 1, 0.36, 1)"

export default class extends Controller {
  static targets = ["sheet", "scrim"]

  connect() {
    this.closing = false
    this.dragging = false
    this.currentY = 0
    this.velocityY = 0
    this.boundOnMove = this.onMove.bind(this)
    this.boundOnUp = this.onUp.bind(this)
  }

  disconnect() {
    this.removeWindowListeners()
  }

  close(event) {
    if (this.closing) return
    if (event?.type === "keydown" && document.getElementById("turbo-confirm")?.open) return

    if (this.isMobileViewport()) {
      this.animateSheetClose()
    } else {
      this.animateDesktopClose()
    }
  }

  startDrag(event) {
    if (this.closing || !this.isMobileViewport() || event.target.closest("button")) return

    this.dragging = true
    this.startY = event.clientY
    this.lastY = event.clientY
    this.lastTime = performance.now()
    this.currentY = 0
    this.velocityY = 0

    this.sheetTarget.classList.add("no-enter-anim", "is-dragging")
    this.sheetTarget.style.transition = ""
    this.scrimTarget.style.animation = "none"
    this.scrimTarget.style.transition = "none"

    if (event.currentTarget.setPointerCapture) {
      try {
        event.currentTarget.setPointerCapture(event.pointerId)
      } catch (_) {}
    }

    window.addEventListener("pointermove", this.boundOnMove)
    window.addEventListener("pointerup", this.boundOnUp)
    window.addEventListener("pointercancel", this.boundOnUp)
  }

  onMove(event) {
    if (!this.dragging) return

    const now = performance.now()
    const rawDy = event.clientY - this.startY
    const dy = rawDy < 0 ? rawDy * UPWARD_RESISTANCE : rawDy
    const dt = Math.max(1, now - this.lastTime)

    this.velocityY = (event.clientY - this.lastY) / dt
    this.lastY = event.clientY
    this.lastTime = now
    this.currentY = dy

    this.sheetTarget.style.transform = `translate3d(0, ${dy}px, 0)`
    if (dy >= 0) {
      const progress = Math.min(1, dy / this.sheetHeight())
      this.scrimTarget.style.opacity = String(1 - progress * 0.9)
    }
  }

  onUp() {
    if (!this.dragging) return

    this.dragging = false
    this.removeWindowListeners()

    if (this.shouldDismiss()) {
      this.animateSheetClose()
    } else {
      this.snapBack()
    }
  }

  animateSheetClose() {
    this.closing = true
    const height = this.sheetHeight()
    const progress = Math.min(1, Math.max(0, this.currentY / height))
    const duration = Math.round(MAX_EXIT_DURATION_MS - progress * EXIT_DURATION_RANGE_MS)

    this.sheetTarget.classList.add("no-enter-anim")
    this.sheetTarget.classList.remove("is-dragging")
    this.sheetTarget.style.transition = `transform ${duration}ms ${EXIT_EASING}`
    this.scrimTarget.style.animation = "none"
    this.scrimTarget.style.transition = `opacity ${duration}ms ${EXIT_EASING}`
    void this.sheetTarget.offsetHeight

    this.sheetTarget.style.transform = `translate3d(0, ${height + 32}px, 0)`
    this.scrimTarget.style.opacity = "0"

    this.teardownAfterTransition(this.sheetTarget, "transform", duration)
  }

  animateDesktopClose() {
    this.closing = true
    this.sheetTarget.classList.add("no-enter-anim")
    this.sheetTarget.style.transition = `opacity ${DESKTOP_EXIT_DURATION_MS}ms ease, transform ${DESKTOP_EXIT_DURATION_MS}ms ease`
    this.scrimTarget.style.animation = "none"
    this.scrimTarget.style.transition = `opacity ${DESKTOP_EXIT_DURATION_MS}ms ease`
    void this.sheetTarget.offsetHeight

    this.sheetTarget.style.opacity = "0"
    this.sheetTarget.style.transform = "translate3d(0, 8px, 0) scale(0.98)"
    this.scrimTarget.style.opacity = "0"

    this.teardownAfterTransition(this.sheetTarget, "opacity", DESKTOP_EXIT_DURATION_MS)
  }

  snapBack() {
    this.sheetTarget.classList.add("no-enter-anim")
    this.sheetTarget.classList.remove("is-dragging")
    this.sheetTarget.style.transition = `transform ${SNAP_BACK_DURATION_MS}ms ${SNAP_EASING}`
    this.scrimTarget.style.transition = "opacity 260ms ease"
    void this.sheetTarget.offsetHeight

    this.sheetTarget.style.transform = "translate3d(0, 0, 0)"
    this.scrimTarget.style.opacity = "1"

    setTimeout(() => {
      if (this.dragging || this.closing) return
      this.sheetTarget.style.transition = ""
      this.sheetTarget.style.transform = ""
      this.scrimTarget.style.transition = ""
    }, SNAP_BACK_DURATION_MS + 20)
  }

  teardownAfterTransition(target, propertyName, duration) {
    let finished = false
    const cleanup = () => {
      if (finished) return
      finished = true
      this.clearFrame()
    }

    target.addEventListener("transitionend", event => {
      if (event.propertyName === propertyName) cleanup()
    }, { once: true })
    setTimeout(cleanup, duration + 60)
  }

  clearFrame() {
    const frame = this.element.closest("turbo-frame")
    if (frame) {
      frame.innerHTML = ""
      frame.removeAttribute("src")
    } else {
      this.element.remove()
    }
  }

  shouldDismiss() {
    const pastDistance = this.currentY > this.sheetHeight() * CLOSE_DISTANCE_RATIO
    const fastFlick = this.velocityY > CLOSE_VELOCITY_PX_MS && this.currentY > MIN_FLICK_DISTANCE_PX
    return pastDistance || fastFlick
  }

  sheetHeight() {
    return this.sheetTarget.getBoundingClientRect().height || 520
  }

  isMobileViewport() {
    return window.innerWidth < MOBILE_BREAKPOINT_PX
  }

  removeWindowListeners() {
    window.removeEventListener("pointermove", this.boundOnMove)
    window.removeEventListener("pointerup", this.boundOnUp)
    window.removeEventListener("pointercancel", this.boundOnUp)
  }
}
