import { Controller } from "@hotwired/stimulus"
import consumer from "channels/consumer"
import { marked } from "marked"

const ESCAPE_MAP = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }
const STREAM_TIMEOUT_MS = 2 * 60 * 1000
const FAILED_HTML = '<span class="text-red-500">Something went wrong.</span>'

marked.use({
  renderer: {
    html({ text }) {
      return text.replace(/[&<>"']/g, (c) => ESCAPE_MAP[c])
    }
  }
})

export default class extends Controller {
  static values = { conversationId: Number }
  static targets = ["content", "indicator"]

  connect() {
    this.lastSeq = 0
    this.finished = false
    this._startTimeout()
    this.subscription = consumer.subscriptions.create(
      { channel: "ConversationChannel", conversation_id: this.conversationIdValue },
      { received: (data) => this.handleMessage(data) }
    )
  }

  disconnect() {
    this._clearTimeout()
    this.subscription?.unsubscribe()
  }

  handleMessage(data) {
    if (this.finished) return

    if (data.type === "fragment") {
      if (typeof data.seq !== "number" || data.seq <= this.lastSeq) return

      this.lastSeq = data.seq
      this.indicatorTarget.hidden = true
      this.contentTarget.innerHTML = marked.parse(data.content)
      this._startTimeout()
    } else if (data.type === "complete") {
      this.finished = true
      this._clearTimeout()
      this.indicatorTarget.hidden = true
      this.contentTarget.innerHTML = marked.parse(data.content)
      this.subscription.unsubscribe()
    } else if (data.type === "failed") {
      this.finished = true
      this._clearTimeout()
      this.indicatorTarget.hidden = true
      this.contentTarget.innerHTML = FAILED_HTML
      this.subscription.unsubscribe()
    }
  }

  _startTimeout() {
    this._clearTimeout()
    this._timeoutId = setTimeout(() => this._handleTimeout(), STREAM_TIMEOUT_MS)
  }

  _clearTimeout() {
    if (this._timeoutId) {
      clearTimeout(this._timeoutId)
      this._timeoutId = null
    }
  }

  _handleTimeout() {
    this.indicatorTarget.hidden = true
    this.contentTarget.innerHTML = FAILED_HTML
    this.subscription.unsubscribe()
  }
}
