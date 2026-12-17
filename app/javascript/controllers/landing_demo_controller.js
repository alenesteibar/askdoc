import { Controller } from "@hotwired/stimulus"

const FIRST_STEP_DELAY = 300
const RESTART_PAUSE = 900
const TYPING_SPEED = 55

// Plays the landing demo step by step and lights up the headline word that matches the step.
// Elements with data-in="N" get the class "on" from step N until their optional data-out step.
export default class extends Controller {
  static targets = ["stage", "word"]
  static values = { durations: Array, words: Object }

  connect() {
    this.resizeObserver = new ResizeObserver(() => this.placeMovers())
    this.resizeObserver.observe(this.stageTarget)

    if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
      this.show(Infinity)
    } else {
      this.show(-1)
      this.timer = setTimeout(() => this.next(), FIRST_STEP_DELAY)
    }
  }

  disconnect() {
    clearTimeout(this.timer)
    this.resizeObserver.disconnect()
    this.typedElements.forEach((el) => clearInterval(el.typingTimer))
  }

  next() {
    this.step = this.step + 1 >= this.durationsValue.length ? -1 : this.step + 1
    this.show(this.step, true)
    this.timer = setTimeout(() => this.next(), this.step === -1 ? RESTART_PAUSE : this.durationsValue[this.step])
  }

  // Step -1 is the empty starting state; it jumps there without animating the movers back.
  show(step, animate = false) {
    this.step = step
    this.stageTarget.classList.toggle("snap", step === -1)
    this.stageTarget.querySelectorAll("[data-in]").forEach((el) => this.toggleElement(el, step, animate))
    this.placeMovers()
    this.highlightWord(step)
    if (step === -1) requestAnimationFrame(() => requestAnimationFrame(() => this.stageTarget.classList.remove("snap")))
  }

  toggleElement(el, step, animate) {
    const on = step >= Number(el.dataset.in) && step < Number(el.dataset.out ?? Infinity)
    if (on === el.classList.contains("on")) return

    el.classList.toggle("on", on)
    if (!el.dataset.type) return
    if (on && animate) this.typeText(el)
    else this.setText(el, on ? el.dataset.type : "")
  }

  typeText(el) {
    const chars = [...el.dataset.type]
    let count = 0
    this.setText(el, "")
    el.classList.add("typing")
    el.typingTimer = setInterval(() => {
      el.textContent = chars.slice(0, ++count).join("")
      if (count >= chars.length) this.setText(el, el.textContent)
    }, TYPING_SPEED)
  }

  setText(el, text) {
    clearInterval(el.typingTimer)
    el.classList.remove("typing")
    el.textContent = text
  }

  // Movers (cursor, dragged file, flying answer) sit on the last waypoint of data-path="step:selector;...".
  placeMovers() {
    const stage = this.stageTarget.getBoundingClientRect()
    this.stageTarget.querySelectorAll("[data-path]").forEach((mover) => {
      const target = this.stageTarget.querySelector(this.waypointFor(mover, this.step))
      if (!target) return

      const box = target.getBoundingClientRect()
      const x = box.left - stage.left + box.width / 2
      const y = box.top - stage.top + box.height / 2
      const tip = mover.dataset.anchor === "tip"
      mover.style.setProperty("--mx", `${tip ? x - 3 : x - mover.offsetWidth / 2}px`)
      mover.style.setProperty("--my", `${tip ? y - 2 : y - mover.offsetHeight / 2}px`)
    })
  }

  waypointFor(mover, step) {
    let selector = null
    mover.dataset.path.split(";").forEach((point) => {
      const [from, target] = point.split(/:(.+)/)
      if (selector === null || step >= Number(from)) selector = target
    })
    return selector
  }

  highlightWord(step) {
    let active = null
    Object.entries(this.wordsValue).forEach(([from, word]) => { if (step >= Number(from)) active = word })
    this.wordTargets.forEach((el) => el.classList.toggle("active", el.dataset.word === active))
  }

  get typedElements() {
    return this.stageTarget.querySelectorAll("[data-type]")
  }
}
