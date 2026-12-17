import { Controller } from "@hotwired/stimulus"

// Fades items in the first time they scroll into view.
export default class extends Controller {
  static targets = ["item"]

  connect() {
    this.observer = new IntersectionObserver((entries) => this.revealVisible(entries), { rootMargin: "0px 0px -8% 0px" })
    this.itemTargets.forEach((item) => this.observer.observe(item))
  }

  disconnect() {
    this.observer.disconnect()
  }

  revealVisible(entries) {
    entries.filter((entry) => entry.isIntersecting).forEach(({ target }) => {
      target.classList.add("visible")
      this.observer.unobserve(target)
    })
  }
}
