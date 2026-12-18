import { Controller } from "@hotwired/stimulus"

const EXIT_DURATION_MS = 180

export default class extends Controller {
  static values = { delay: { type: Number, default: 4000 } }

  connect() {
    this.dismissing = false
    this.remaining = this.delayValue
    this.startTimer()
  }

  disconnect() {
    this.clearTimer()
  }

  pause() {
    if (this.dismissing || !this.timer) return

    this.remaining = Math.max(0, this.remaining - (Date.now() - this.startedAt))
    this.clearTimer()
  }

  resume() {
    if (this.dismissing) return

    this.startTimer()
  }

  dismiss() {
    if (this.dismissing) return

    this.dismissing = true
    this.clearTimer()
    this.element.classList.add("flash-toast-leaving")
    window.setTimeout(() => this.element.remove(), EXIT_DURATION_MS)
  }

  startTimer() {
    if (this.remaining <= 0) {
      this.dismiss()
      return
    }

    this.startedAt = Date.now()
    this.timer = window.setTimeout(() => this.dismiss(), this.remaining)
  }

  clearTimer() {
    if (!this.timer) return

    window.clearTimeout(this.timer)
    this.timer = null
  }
}
