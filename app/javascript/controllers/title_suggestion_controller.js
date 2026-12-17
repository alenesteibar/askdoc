import { Controller } from "@hotwired/stimulus"

const CSRF_SELECTOR = 'meta[name="csrf-token"]'
const LOADING_PLACEHOLDER = "Suggesting a title…"
const LOCKED_PLACEHOLDER = "Choose a PDF first"

// The title belongs to the PDF: the field stays locked until a file is picked,
// then fills with an AI suggestion unless the user has typed a title meanwhile.
export default class extends Controller {
  static targets = ["title"]
  static values = { url: String }

  connect() {
    this.defaultPlaceholder = this.titleTarget.placeholder
    this.suggestedTitle = null
    // A title kept after a failed submit stays editable.
    if (this.titleTarget.value.trim() === "") this.lockTitle()
  }

  async suggest(event) {
    this.unlockTitle()
    if (!this.titleIsReplaceable()) return

    const request = this.startRequest()
    try {
      const title = await this.fetchTitle(event.detail.file, request.signal)
      if (title && this.titleIsReplaceable()) this.fillTitle(title)
    } catch {
      // No suggestion: the user types the title, as before.
    } finally {
      if (request === this.request) this.stopLoading()
    }
  }

  // The file is gone, so any title written for it goes too.
  clear() {
    this.request?.abort()
    this.stopLoading()
    this.suggestedTitle = null
    this.setTitle("")
    this.lockTitle()
  }

  lockTitle() {
    this.titleTarget.disabled = true
    this.titleTarget.placeholder = LOCKED_PLACEHOLDER
  }

  unlockTitle() {
    this.titleTarget.disabled = false
    this.titleTarget.placeholder = this.defaultPlaceholder
  }

  startRequest() {
    this.request?.abort()
    this.request = new AbortController()
    this.clearSuggestedTitle()
    this.titleTarget.placeholder = LOADING_PLACEHOLDER
    return this.request
  }

  clearSuggestedTitle() {
    if (this.titleTarget.value.trim() === this.suggestedTitle) this.titleTarget.value = ""
    this.suggestedTitle = null
  }

  stopLoading() {
    this.request = null
    this.titleTarget.placeholder = this.defaultPlaceholder
  }

  async fetchTitle(file, signal) {
    const body = new FormData()
    body.append("file", file)

    const response = await fetch(this.urlValue, {
      method: "POST",
      body,
      signal,
      headers: { "X-CSRF-Token": this.csrfToken(), Accept: "application/json" }
    })
    if (!response.ok) return null

    return (await response.json()).title
  }

  fillTitle(title) {
    this.suggestedTitle = title
    this.setTitle(title)
  }

  // The input event lets document-upload clear any title error it is showing.
  setTitle(value) {
    this.titleTarget.value = value
    this.titleTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  titleIsReplaceable() {
    const current = this.titleTarget.value.trim()
    return current === "" || current === this.suggestedTitle
  }

  csrfToken() {
    return document.querySelector(CSRF_SELECTOR)?.content
  }
}
