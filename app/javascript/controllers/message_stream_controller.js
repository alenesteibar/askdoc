import { Controller } from "@hotwired/stimulus"
import consumer from "channels/consumer"
import { marked } from "marked"

const ESCAPE_MAP = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }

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
    this.buffer = ""
    this.subscription = consumer.subscriptions.create(
      { channel: "ConversationChannel", conversation_id: this.conversationIdValue },
      { received: (data) => this.handleMessage(data) }
    )
  }

  disconnect() {
    this.subscription?.unsubscribe()
  }

  handleMessage(data) {
    if (data.type === "fragment") {
      this.indicatorTarget.hidden = true
      this.buffer += data.content
      this.contentTarget.innerHTML = marked.parse(this.buffer)
    } else if (data.type === "complete") {
      this.indicatorTarget.hidden = true
      this.contentTarget.innerHTML = marked.parse(data.content)
      this.subscription.unsubscribe()
    } else if (data.type === "failed") {
      this.indicatorTarget.hidden = true
      this.contentTarget.innerHTML = "<span class=\"text-red-500\">Something went wrong.</span>"
      this.subscription.unsubscribe()
    }
  }
}
