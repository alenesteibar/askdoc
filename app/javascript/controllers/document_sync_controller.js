import { Controller } from "@hotwired/stimulus"

const STREAM_SELECTOR = "turbo-cable-stream-source[data-documents-stream]"

// Re-syncs the documents frame once after the Turbo Stream subscription is confirmed,
// closing the race window where a job transitions status during a redirect.
export default class extends Controller {
  static targets = ["frame"]

  connect() {
    this.synced = false
    const stream = document.querySelector(STREAM_SELECTOR)
    if (!stream) return

    if (stream.hasAttribute("connected")) {
      this.syncOnce()
    } else {
      this.observer = new MutationObserver(() => {
        if (stream.hasAttribute("connected")) this.syncOnce()
      })
      this.observer.observe(stream, { attributes: true, attributeFilter: ["connected"] })
    }
  }

  disconnect() {
    this.observer?.disconnect()
  }

  syncOnce() {
    if (this.synced) return

    this.synced = true
    this.observer?.disconnect()
    this.frameTarget.src = window.location.href
  }
}
