import { Controller } from "@hotwired/stimulus"

const DEFAULT_DELAY_MS = 400

export default class extends Controller {
  static targets = ["input", "clearButton", "spinner", "searchIcon"]
  static values = { delay: { type: Number, default: DEFAULT_DELAY_MS } }

  connect() {
    this.lastSubmittedQuery = this.currentQuery()
    this.toggleClearButton()
  }

  disconnect() {
    clearTimeout(this.timeout)
  }

  search() {
    this.toggleClearButton()
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.submitIfChanged(), this.delayValue)
  }

  clear() {
    clearTimeout(this.timeout)
    this.inputTarget.value = ""
    this.toggleClearButton()
    this.submitIfChanged()
    this.inputTarget.focus()
  }

  showLoading() {
    this.searchIconTarget.classList.add("hidden")
    this.spinnerTarget.classList.remove("hidden")
  }

  hideLoading() {
    this.spinnerTarget.classList.add("hidden")
    this.searchIconTarget.classList.remove("hidden")
  }

  submitIfChanged() {
    const query = this.currentQuery()
    if (query === this.lastSubmittedQuery) return

    this.lastSubmittedQuery = query
    this.element.requestSubmit()
  }

  toggleClearButton() {
    this.clearButtonTarget.classList.toggle("hidden", this.inputTarget.value.length === 0)
  }

  currentQuery() {
    return this.inputTarget.value.trim()
  }
}
