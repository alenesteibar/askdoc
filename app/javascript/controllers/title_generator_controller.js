import { Controller } from "@hotwired/stimulus"

const LOADING_LABEL = "Generating..."
const ERROR_MESSAGE = "Could not generate a title. Please try again."

export default class extends Controller {
  static values = { url: String }
  static targets = ["input", "button", "error"]

  async generate() {
    this.startLoading()

    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "X-CSRF-Token": this.csrfToken(), "Accept": "application/json" }
      })
      if (!response.ok) throw new Error(`Request failed with ${response.status}`)

      this.applyTitle((await response.json()).title)
    } catch {
      this.showError()
    } finally {
      this.stopLoading()
    }
  }

  applyTitle(title) {
    this.inputTarget.value = title
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  startLoading() {
    this.errorTarget.classList.add("hidden")
    this.buttonLabel = this.buttonTarget.textContent
    this.buttonTarget.disabled = true
    this.buttonTarget.textContent = LOADING_LABEL
  }

  stopLoading() {
    this.buttonTarget.disabled = false
    this.buttonTarget.textContent = this.buttonLabel
  }

  showError() {
    this.errorTarget.textContent = ERROR_MESSAGE
    this.errorTarget.classList.remove("hidden")
  }

  csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
