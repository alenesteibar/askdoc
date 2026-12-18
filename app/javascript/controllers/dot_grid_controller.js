import { Controller } from "@hotwired/stimulus"

const PHONE_WIDTH = 600
const BLUE = [30, 79, 255]
const PALE = [213, 223, 243]
const RIPPLE_LIFE = 1100

// Dotted background behind the hero. Dots near the pointer grow, turn blue and move aside;
// a click sends a ripple. Desktop only: phones have no pointer and the demo already moves.
export default class extends Controller {
  static targets = ["canvas", "copy"]
  static values = { calmClicks: { type: Boolean, default: false } }

  connect() {
    this.canvas = this.canvasTarget.getContext("2d")
    this.reducedMotion = matchMedia("(prefers-reduced-motion: reduce)").matches
    this.focus = null
    this.target = null
    this.inside = false
    this.strength = 0
    this.ripples = []
    this.last = performance.now()
    this.bindPointer()
    this.tick(performance.now())
  }

  disconnect() {
    cancelAnimationFrame(this.frame)
    this.unbindPointer()
  }

  bindPointer() {
    this.onMove = (event) => this.enter(this.localPoint(event))
    this.onDown = (event) => {
      if (this.calmClicksValue && this.hasCopyTarget && this.copyTarget.contains(event.target)) return
      this.enter(this.localPoint(event))
      this.ripples.push({ x: this.target[0], y: this.target[1], t: performance.now() })
    }
    this.onLeave = () => { this.inside = false }
    this.element.addEventListener("pointermove", this.onMove)
    this.element.addEventListener("pointerdown", this.onDown)
    this.element.addEventListener("pointerleave", this.onLeave)
  }

  unbindPointer() {
    this.element.removeEventListener("pointermove", this.onMove)
    this.element.removeEventListener("pointerdown", this.onDown)
    this.element.removeEventListener("pointerleave", this.onLeave)
  }

  // After the effect has faded out, it comes back right where the pointer enters.
  enter(point) {
    this.target = point
    this.inside = true
    if (this.strength < 0.05) this.focus = [...point]
  }

  localPoint(event) {
    const box = this.element.getBoundingClientRect()
    return [event.clientX - box.left, event.clientY - box.top]
  }

  tick(now) {
    this.frame = requestAnimationFrame((time) => this.tick(time))
    if (this.element.offsetWidth !== this.width || this.element.offsetHeight !== this.height) this.resize()
    if (this.width < PHONE_WIDTH) return

    const dt = Math.max(0, Math.min((now - this.last) / 1000, 0.05))
    this.last = now
    this.follow(dt)
    if (this.idle && this.drawnIdle) return

    this.draw(now)
    this.drawnIdle = this.idle
  }

  follow(dt) {
    this.target ??= [this.width * 0.6, this.height * 0.8]
    this.focus ??= [...this.target]
    const ease = this.reducedMotion ? 1 : 1 - Math.exp(-dt * 9)
    this.focus = this.focus.map((value, i) => value + (this.target[i] - value) * ease)
    const wanted = this.inside ? 1 : 0
    const speed = wanted > this.strength ? 5 : 3
    this.strength = Math.max(0, Math.min(1, this.strength + (wanted - this.strength) * Math.min(1, dt * speed)))
  }

  get idle() {
    return this.strength < 0.001 && this.ripples.length === 0
  }

  resize() {
    this.width = this.element.offsetWidth
    this.height = this.element.offsetHeight
    this.ratio = Math.min(2, window.devicePixelRatio || 1)
    this.canvasTarget.width = Math.round(this.width * this.ratio)
    this.canvasTarget.height = Math.round(this.height * this.ratio)
    this.canvasTarget.hidden = this.width < PHONE_WIDTH
    this.copyBox = this.hasCopyTarget ? this.boxOf(this.copyTarget, 20) : null
    this.drawnIdle = false
  }

  boxOf(el, margin) {
    const outer = this.element.getBoundingClientRect(), box = el.getBoundingClientRect()
    return { x0: box.left - outer.left - margin, x1: box.right - outer.left + margin, y0: box.top - outer.top - margin, y1: box.bottom - outer.top + margin }
  }

  draw(now) {
    const ctx = this.canvas, gap = 26, radius = 140, push = 24
    const [fx, fy] = this.focus
    ctx.setTransform(this.ratio, 0, 0, this.ratio, 0, 0)
    ctx.clearRect(0, 0, this.width, this.height)
    for (let y = gap / 2; y < this.height; y += gap) {
      for (let x = gap / 2; x < this.width; x += gap) {
        const dx = x - fx, dy = y - fy, distance = Math.hypot(dx, dy) || 1
        let force = Math.exp(-((distance / radius) ** 2)) * this.strength
        let ox = (dx / distance) * force * push, oy = (dy / distance) * force * push
        for (const ripple of this.ripples) {
          const wave = this.rippleForce(ripple, x, y, now)
          ox += wave.ox; oy += wave.oy; force = Math.max(force, wave.force)
        }
        this.drawDot(x + ox, y + oy, force, this.calmness(x, y))
      }
    }
    this.ripples = this.ripples.filter((ripple) => now - ripple.t < RIPPLE_LIFE)
  }

  // A ring that grows from the click and pushes dots outward as it passes.
  rippleForce(ripple, x, y, now) {
    const age = (now - ripple.t) / 1000, ring = age * 420, distance = Math.hypot(x - ripple.x, y - ripple.y) || 1
    const g = Math.exp(-(((distance - ring) / 28) ** 2)) * Math.max(0, 1 - age / 1.1)
    return { ox: ((x - ripple.x) / distance) * g * 10, oy: ((y - ripple.y) / distance) * g * 10, force: g * 0.8 }
  }

  // Softer behind the headline and text, so they stay easy to read.
  calmness(x, y) {
    const box = this.copyBox
    if (!box) return 1
    return x > box.x0 && x < box.x1 && y > box.y0 && y < box.y1 ? 0.4 : 1
  }

  drawDot(x, y, force, calm) {
    const ctx = this.canvas, mix = force * calm
    const color = PALE.map((value, i) => Math.round(value + (BLUE[i] - value) * mix))
    ctx.fillStyle = `rgba(${color.join(",")},${0.55 + 0.45 * mix})`
    ctx.beginPath()
    ctx.arc(x, y, (1.2 + 3.2 * force) * (0.75 + 0.25 * calm), 0, Math.PI * 2)
    ctx.fill()
  }
}
