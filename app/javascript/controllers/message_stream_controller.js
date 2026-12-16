import { Controller } from "@hotwired/stimulus"
import consumer from "channels/consumer"
import { marked } from "marked"

const ESCAPE_MAP = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }
const STREAM_TIMEOUT_MS = 2 * 60 * 1000
const MIN_CHARS_PER_FRAME = 2
const CATCHUP_DIVISOR = 12
const HIGH_SURROGATE_MIN = 0xD800
const HIGH_SURROGATE_MAX = 0xDBFF
const RESET_TYPE = "reset"
const REPLACE_ACTION = "replace"
const BEFORE_STREAM_RENDER_EVENT = "turbo:before-stream-render"
const FAILED_HTML = '<span class="text-red-500">Something went wrong.</span>'
const CITATION_MARKER_REGEX = /\[(\d+)\]/g
const SKIPPED_CITATION_SELECTOR = "code, pre, a, button"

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
    this.targetContent = ""
    this.displayedLength = 0
    this._rafId = null
    this._idleResolvers = []
    this._deferReplace = (event) => this._deferReplaceUntilIdle(event)
    document.addEventListener(BEFORE_STREAM_RENDER_EVENT, this._deferReplace)
    this._startTimeout()
    this.subscription = consumer.subscriptions.create(
      { channel: "ConversationChannel", conversation_id: this.conversationIdValue },
      { received: (data) => this.handleMessage(data) }
    )
  }

  disconnect() {
    document.removeEventListener(BEFORE_STREAM_RENDER_EVENT, this._deferReplace)
    this._clearTimeout()
    this._cancelRender()
    this.subscription?.unsubscribe()
  }

  handleMessage(data) {
    if (this.finished) return

    if (data.type === "fragment") {
      this._handleFragment(data)
    } else if (data.type === "complete") {
      this._handleComplete(data)
    } else if (data.type === "failed") {
      this._handleFailed()
    } else if (data.type === RESET_TYPE) {
      this._handleReset()
    }
  }

  _handleFragment(data) {
    if (typeof data.seq !== "number" || data.seq <= this.lastSeq) return

    this.lastSeq = data.seq
    this.targetContent = data.content
    this.indicatorTarget.hidden = true
    this._scheduleRender()
    this._startTimeout()
  }

  // Keeps animating up to the final content instead of jumping to it.
  _handleComplete(data) {
    this.finished = true
    this._clearTimeout()
    this.indicatorTarget.hidden = true
    this.targetContent = data.content
    this.subscription.unsubscribe()
    this._scheduleRender()
  }

  // A retry streams from seq 1, so drop the failed attempt's partial output.
  _handleReset() {
    this._cancelRender()
    this._resetStream()
    this.indicatorTarget.hidden = false
    this._startTimeout()
  }

  _resetStream() {
    this.lastSeq = 0
    this.targetContent = ""
    this.displayedLength = 0
    this.contentTarget.innerHTML = ""
  }

  _handleFailed() {
    this.finished = true
    this._clearTimeout()
    this._cancelRender()
    this.indicatorTarget.hidden = true
    this.contentTarget.innerHTML = FAILED_HTML
    this.subscription.unsubscribe()
  }

  // Holds the server's replace of this message until the animation has caught up.
  _deferReplaceUntilIdle(event) {
    if (!this._isOwnReplace(event.target) || !this._isAnimating()) return

    const render = event.detail.render
    event.detail.render = async (streamElement) => {
      await this._waitForIdle()
      await render(streamElement)
    }
  }

  _isOwnReplace(streamElement) {
    return streamElement.action === REPLACE_ACTION && streamElement.target === this.element.id
  }

  _isAnimating() {
    return this._rafId !== null
  }

  _waitForIdle() {
    return new Promise((resolve) => this._idleResolvers.push(resolve))
  }

  _resolveIdle() {
    this._idleResolvers.forEach((resolve) => resolve())
    this._idleResolvers = []
  }

  _scheduleRender() {
    if (this._isAnimating()) return

    this._rafId = requestAnimationFrame(() => this._renderFrame())
  }

  _cancelRender() {
    if (this._isAnimating()) {
      cancelAnimationFrame(this._rafId)
      this._rafId = null
    }
    this._resolveIdle()
  }

  _renderFrame() {
    this._rafId = null
    this.displayedLength = this._nextDisplayedLength()
    this.contentTarget.innerHTML = marked.parse(this.targetContent.slice(0, this.displayedLength))
    this._styleCitationMarkers()

    if (this._caughtUp()) {
      this._resolveIdle()
    } else {
      this._scheduleRender()
    }
  }

  _styleCitationMarkers() {
    const walker = document.createTreeWalker(this.contentTarget, NodeFilter.SHOW_TEXT)
    const nodes = []
    let node
    while ((node = walker.nextNode())) {
      if (!node.parentElement?.closest(SKIPPED_CITATION_SELECTOR) && CITATION_MARKER_REGEX.test(node.nodeValue)) {
        nodes.push(node)
      }
      CITATION_MARKER_REGEX.lastIndex = 0
    }

    const renumberMap = new Map()
    nodes.forEach((textNode) => this._replaceMarkersInTextNode(textNode, renumberMap))
  }

  _replaceMarkersInTextNode(textNode, renumberMap) {
    const text = textNode.nodeValue
    const fragment = document.createDocumentFragment()
    let lastIndex = 0

    for (const match of text.matchAll(CITATION_MARKER_REGEX)) {
      if (match.index > lastIndex) {
        fragment.appendChild(document.createTextNode(text.slice(lastIndex, match.index)))
      }
      const rawNumber = match[1]
      if (!renumberMap.has(rawNumber)) {
        renumberMap.set(rawNumber, renumberMap.size + 1)
      }
      const pill = document.createElement("span")
      pill.className = "citation-pill"
      pill.textContent = String(renumberMap.get(rawNumber))
      fragment.appendChild(pill)
      lastIndex = match.index + match[0].length
    }

    if (lastIndex < text.length) {
      fragment.appendChild(document.createTextNode(text.slice(lastIndex)))
    }

    textNode.replaceWith(fragment)
  }

  // Shows a few more characters per frame, more when unread text piles up.
  _nextDisplayedLength() {
    const remaining = this.targetContent.length - this.displayedLength
    const step = Math.max(MIN_CHARS_PER_FRAME, Math.ceil(remaining / CATCHUP_DIVISOR))
    let next = Math.min(this.displayedLength + step, this.targetContent.length)

    if (next < this.targetContent.length && this._isHighSurrogate(this.targetContent.charCodeAt(next - 1))) {
      next += 1
    }

    return next
  }

  _caughtUp() {
    return this.displayedLength >= this.targetContent.length
  }

  _isHighSurrogate(code) {
    return code >= HIGH_SURROGATE_MIN && code <= HIGH_SURROGATE_MAX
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
    this.finished = true
    this._cancelRender()
    this.indicatorTarget.hidden = true
    this.contentTarget.innerHTML = FAILED_HTML
    this.subscription.unsubscribe()
  }
}
