import { Controller } from "@hotwired/stimulus"

const POPOVER_GAP = 14
const VIEWPORT_MARGIN = 12
const MIN_TOP_OFFSET = 12
const TAIL_TOP_OFFSET = 22
const TAIL_MIN_TOP = 12
const TAIL_BOTTOM_PADDING = 28
const TAIL_HALF_HEIGHT = 9
const DESKTOP_BREAKPOINT = 768
const SHEET_CLOSE_MS = 280
const GESTURE_LOCK_PX = 8
const EXPAND_DRAG_PX = 55
const CLOSE_DRAG_PX = 75
const FAST_CLOSE_FROM_EXPANDED_PX = 160
const FLICK_CLOSE_VELOCITY = 0.45
const FLICK_EXPAND_VELOCITY = 0.35
const FLICK_FAST_CLOSE_VELOCITY = 0.7
const SWIPE_RATIO = 0.22
const SWIPE_FLICK_PX = 25
const SWIPE_FLICK_VELOCITY = 0.35
const RUBBER_BAND_X = 0.25
const RUBBER_BAND_Y = 0.15
const BACKDROP_FADE_DISTANCE = 240
const BACKDROP_MAX_DIM = 0.85
const ACTIVE_CLASS = "is-active"
const ACTIVE_DOT_CLASSES = ["bg-indigo-600", "text-white"]
const INACTIVE_DOT_CLASSES = ["text-gray-500", "hover:bg-gray-200/70"]

export default class extends Controller {
  static targets = ["popover", "tail", "frame", "backdrop"]

  connect() {
    this.activeCitationId = null
    this.anchor = null
    this.isOpen = false
    this.isExpanded = false
    this.currentSlideIndex = 0
    this.citationIds = []
    this._drag = null
    this._closeTimer = null

    this._onDocumentClick = (event) => this._handleDocumentClick(event)
    this._onKeydown = (event) => this._handleKeydown(event)
    this._onReposition = () => this.reposition()
    this._onTouchStart = (event) => this._handleTouchStart(event)
    this._onTouchMove = (event) => this._handleTouchMove(event)
    this._onTouchEnd = () => this._handleTouchEnd()

    document.addEventListener("click", this._onDocumentClick)
    document.addEventListener("keydown", this._onKeydown)
    window.addEventListener("resize", this._onReposition)

    this.popoverTarget.addEventListener("touchstart", this._onTouchStart, { passive: true })
    this.popoverTarget.addEventListener("touchmove", this._onTouchMove, { passive: false })
    this.popoverTarget.addEventListener("touchend", this._onTouchEnd, { passive: true })

    this.scroller = document.getElementById("messages-scroll")
    this.scroller?.addEventListener("scroll", this._onReposition, { passive: true })
  }

  disconnect() {
    this._clearCloseTimer()
    document.removeEventListener("click", this._onDocumentClick)
    document.removeEventListener("keydown", this._onKeydown)
    window.removeEventListener("resize", this._onReposition)
    this.popoverTarget.removeEventListener("touchstart", this._onTouchStart)
    this.popoverTarget.removeEventListener("touchmove", this._onTouchMove)
    this.popoverTarget.removeEventListener("touchend", this._onTouchEnd)
    this.scroller?.removeEventListener("scroll", this._onReposition)
  }

  open(event) {
    const trigger = event.currentTarget
    const citationId = trigger.dataset.citationId

    if (this._isSameTriggerOpen(citationId, trigger)) {
      event.preventDefault()
      this.close()
      return
    }

    this._clearCloseTimer()
    this.anchor = trigger
    this.activeCitationId = citationId

    // If the citation is already loaded in the current carousel, slide to it without a network fetch.
    const existingIndex = this.citationIds.indexOf(citationId)
    if (this.isOpen && existingIndex !== -1) {
      event.preventDefault()
      this._activateSlide(existingIndex, true)
      if (this._isDesktop()) this._positionDesktop()
      return
    }

    this._updateHighlights()
    if (this._isDesktop()) {
      this._openDesktop()
    } else {
      this._openBottomSheet()
    }
  }

  onFrameLoad() {
    if (!this.activeCitationId) return

    this._readCarouselMetadata()
    this._applyMobileScrollHeights()

    if (this._isDesktop()) {
      this._positionDesktop()
    }
  }

  goToSlide(event) {
    const index = Number(event.currentTarget.dataset.slideIndex)
    if (Number.isNaN(index)) return

    this._activateSlide(index, true)
  }

  reposition() {
    if (!this.isOpen || !this.anchor) return

    if (!this._isDesktop()) {
      this._applyMobileScrollHeights()
      return
    }

    if (!this._isAnchorVisible()) {
      this.close()
      return
    }

    this._positionDesktop()
  }

  close() {
    if (!this.isOpen) return

    this.isOpen = false
    this.isExpanded = false
    this.activeCitationId = null
    this.anchor = null
    this._updateHighlights()

    if (this._isDesktop()) {
      this._hideImmediately()
    } else {
      this._closeBottomSheet()
    }
  }

  _isDesktop() {
    return window.innerWidth >= DESKTOP_BREAKPOINT
  }

  _isSameTriggerOpen(citationId, trigger) {
    return this.isOpen && this.activeCitationId === citationId && this.anchor === trigger
  }

  _clearCloseTimer() {
    if (this._closeTimer) {
      clearTimeout(this._closeTimer)
      this._closeTimer = null
    }
  }

  _hideImmediately() {
    this._resetSheetStyles()
    this.popoverTarget.classList.add("hidden")
    this.backdropTarget.classList.add("hidden")
    this.backdropTarget.style.opacity = "0"
  }

  _openDesktop() {
    this.isOpen = true
    this.isExpanded = false
    this.backdropTarget.classList.add("hidden")
    this.backdropTarget.style.opacity = "0"
    this._clearMobileScrollHeights()
    this._resetSheetStyles()
    this._positionDesktop()
  }

  _openBottomSheet() {
    const wasOpen = this.isOpen
    this.isOpen = true
    this.isExpanded = false
    this.popoverTarget.style.left = ""
    this.popoverTarget.style.top = ""
    this.popoverTarget.style.visibility = "visible"
    this.tailTarget.classList.add("hidden")
    this.backdropTarget.classList.remove("hidden")
    this.popoverTarget.classList.remove("hidden")

    if (wasOpen) {
      this._applyMobileScrollHeights()
      return
    }

    this.popoverTarget.style.transition = "none"
    this.popoverTarget.style.transform = "translateY(100%)"
    this.backdropTarget.style.transition = "none"
    this.backdropTarget.style.opacity = "0"

    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        this.popoverTarget.style.transition = ""
        this.popoverTarget.style.transform = "translateY(0)"
        this.backdropTarget.style.transition = ""
        this.backdropTarget.style.opacity = "1"
      })
    })
  }

  _closeBottomSheet() {
    this.popoverTarget.style.transition = ""
    this.popoverTarget.style.transform = "translateY(100%)"
    this.backdropTarget.style.transition = ""
    this.backdropTarget.style.opacity = "0"

    this._closeTimer = setTimeout(() => {
      this._hideImmediately()
      this._closeTimer = null
    }, SHEET_CLOSE_MS)
  }

  _positionDesktop() {
    const popover = this.popoverTarget
    popover.style.visibility = "hidden"
    popover.classList.remove("hidden")

    const anchorRect = this.anchor.getBoundingClientRect()
    const popoverRect = popover.getBoundingClientRect()

    if (anchorRect.right + POPOVER_GAP + popoverRect.width <= window.innerWidth - VIEWPORT_MARGIN) {
      this._positionToRight(anchorRect, popoverRect)
    } else {
      this._positionCentered(anchorRect, popoverRect)
    }

    popover.style.visibility = "visible"
  }

  _positionToRight(anchorRect, popoverRect) {
    const left = anchorRect.right + POPOVER_GAP
    const anchorCenterY = anchorRect.top + anchorRect.height / 2
    const top = this._clampVertical(anchorCenterY - TAIL_TOP_OFFSET, popoverRect.height)
    const tailTop = Math.max(TAIL_MIN_TOP, Math.min(anchorCenterY - top - TAIL_HALF_HEIGHT, popoverRect.height - TAIL_BOTTOM_PADDING))

    this.popoverTarget.style.left = `${left}px`
    this.popoverTarget.style.top = `${top}px`
    this.tailTarget.style.top = `${tailTop}px`
    this.tailTarget.classList.remove("hidden")
  }

  _positionCentered(anchorRect, popoverRect) {
    const left = Math.max(VIEWPORT_MARGIN, (window.innerWidth - popoverRect.width) / 2)
    const top = this._clampVertical(anchorRect.bottom + VIEWPORT_MARGIN, popoverRect.height)

    this.popoverTarget.style.left = `${left}px`
    this.popoverTarget.style.top = `${top}px`
    this.tailTarget.classList.add("hidden")
  }

  _clampVertical(desiredTop, height) {
    const maxTop = Math.max(MIN_TOP_OFFSET, window.innerHeight - height - VIEWPORT_MARGIN)
    return Math.max(MIN_TOP_OFFSET, Math.min(desiredTop, maxTop))
  }

  _isAnchorVisible() {
    if (!this.anchor.isConnected) return false
    if (!this.scroller) return true

    const anchorRect = this.anchor.getBoundingClientRect()
    const scrollerRect = this.scroller.getBoundingClientRect()
    return anchorRect.bottom >= scrollerRect.top && anchorRect.top <= scrollerRect.bottom
  }

  _readCarouselMetadata() {
    const carousel = this.frameTarget.querySelector("[data-citation-carousel]")
    if (!carousel) return

    this.citationIds = carousel.dataset.citationIds ? carousel.dataset.citationIds.split(",") : []
    this.currentSlideIndex = Number(carousel.dataset.initialIndex || 0)
    this.activeCitationId = this.citationIds[this.currentSlideIndex] || this.activeCitationId
    this._updateHighlights()
  }

  _activateSlide(index, animate) {
    if (index < 0 || index >= this.citationIds.length) return

    this.currentSlideIndex = index
    this.activeCitationId = this.citationIds[index]

    const track = this.frameTarget.querySelector("[data-citation-slides]")
    if (track) {
      track.classList.toggle("is-animating", animate)
      track.style.transform = `translateX(${-index * 100}%)`
    }

    this._syncDocumentLink(index)
    this._syncNavDots(index)
    this._updateHighlights()
  }

  _syncDocumentLink(index) {
    const slides = this.frameTarget.querySelectorAll("[data-citation-slide]")
    const docLink = this.frameTarget.querySelector("[data-citation-doc-link]")
    const activeSlide = slides[index]
    if (docLink && activeSlide?.dataset.documentUrl) {
      docLink.setAttribute("href", activeSlide.dataset.documentUrl)
    }
  }

  _syncNavDots(activeIndex) {
    this.frameTarget.querySelectorAll("[data-citation-nav-dot]").forEach((dot) => {
      const isActive = Number(dot.dataset.slideIndex) === activeIndex
      dot.classList.toggle(ACTIVE_DOT_CLASSES[0], isActive)
      dot.classList.toggle(ACTIVE_DOT_CLASSES[1], isActive)
      dot.classList.toggle(INACTIVE_DOT_CLASSES[0], !isActive)
      dot.classList.toggle(INACTIVE_DOT_CLASSES[1], !isActive)
    })
  }

  _normalScrollHeight() {
    return Math.round(Math.min(240, Math.max(180, window.innerHeight * 0.32)))
  }

  _expandedScrollHeight() {
    return Math.round(Math.max(this._normalScrollHeight() + 120, window.innerHeight * 0.68))
  }

  _applyMobileScrollHeights(heightPx = null, animate = true) {
    if (this._isDesktop()) return

    const targetHeight = heightPx ?? (this.isExpanded ? this._expandedScrollHeight() : this._normalScrollHeight())
    this.frameTarget.querySelectorAll("[data-citation-scroll]").forEach((el) => {
      el.style.transition = animate ? "" : "none"
      el.style.maxHeight = "none"
      el.style.height = `${targetHeight}px`
    })
  }

  _clearMobileScrollHeights() {
    this.frameTarget.querySelectorAll("[data-citation-scroll]").forEach((el) => {
      el.style.transition = ""
      el.style.maxHeight = ""
      el.style.height = ""
    })
  }

  _setExpanded(expanded) {
    this.isExpanded = expanded
    this._applyMobileScrollHeights(null, true)
  }

  _handleTouchStart(event) {
    if (this._isDesktop() || !this.isOpen || event.touches.length !== 1) return
    if (event.target.closest("button, a")) return

    const touch = event.touches[0]
    const scrollEl = event.target.closest("[data-citation-scroll]")
    this._drag = {
      startX: touch.clientX,
      startY: touch.clientY,
      startTime: Date.now(),
      dx: 0,
      dy: 0,
      axis: null,
      startedOnHandle: Boolean(event.target.closest("[data-citation-handle]")),
      startHeight: this.isExpanded ? this._expandedScrollHeight() : this._normalScrollHeight(),
      width: this.popoverTarget.getBoundingClientRect().width || window.innerWidth,
      startIdx: this.currentSlideIndex,
      canDragVertical: !scrollEl || scrollEl.scrollTop <= 0
    }
  }

  _handleTouchMove(event) {
    if (!this._drag || event.touches.length !== 1) return

    const touch = event.touches[0]
    this._drag.dx = touch.clientX - this._drag.startX
    this._drag.dy = touch.clientY - this._drag.startY

    if (!this._drag.axis && Math.max(Math.abs(this._drag.dx), Math.abs(this._drag.dy)) >= GESTURE_LOCK_PX) {
      this._drag.axis = Math.abs(this._drag.dx) > Math.abs(this._drag.dy) ? "x" : "y"
    }

    if (this._drag.axis === "y" && this._drag.canDragVertical) {
      this._dragVertical(event)
    } else if (this._drag.axis === "x" && this.citationIds.length > 1) {
      this._dragHorizontal(event)
    }
  }

  _dragVertical(event) {
    if (event.cancelable) event.preventDefault()

    const normalH = this._normalScrollHeight()
    const expandedH = this._expandedScrollHeight()
    const targetH = this._drag.startHeight - this._drag.dy

    if (targetH >= normalH) {
      const clampedH = targetH > expandedH ? expandedH + (targetH - expandedH) * RUBBER_BAND_Y : targetH
      this.popoverTarget.style.transition = "none"
      this.popoverTarget.style.transform = "translateY(0)"
      this._applyMobileScrollHeights(clampedH, false)
      this.backdropTarget.style.transition = "none"
      this.backdropTarget.style.opacity = "1"
    } else {
      const translateDown = normalH - targetH
      this._applyMobileScrollHeights(normalH, false)
      this.popoverTarget.style.transition = "none"
      this.popoverTarget.style.transform = `translateY(${translateDown}px)`
      const progress = Math.max(0, Math.min(1, translateDown / BACKDROP_FADE_DISTANCE))
      this.backdropTarget.style.transition = "none"
      this.backdropTarget.style.opacity = String(1 - progress * BACKDROP_MAX_DIM)
    }
  }

  _dragHorizontal(event) {
    if (event.cancelable) event.preventDefault()

    const track = this.frameTarget.querySelector("[data-citation-slides]")
    if (!track) return

    const atStart = this._drag.startIdx === 0 && this._drag.dx > 0
    const atEnd = this._drag.startIdx === this.citationIds.length - 1 && this._drag.dx < 0
    const dampedDx = (atStart || atEnd) ? this._drag.dx * RUBBER_BAND_X : this._drag.dx
    const basePx = -this._drag.startIdx * this._drag.width

    track.classList.remove("is-animating")
    track.style.transform = `translateX(${basePx + dampedDx}px)`
  }

  _handleTouchEnd() {
    if (!this._drag) return

    const drag = this._drag
    const elapsed = Math.max(1, Date.now() - drag.startTime)
    this._drag = null

    if (!drag.axis && drag.startedOnHandle && Math.abs(drag.dx) < GESTURE_LOCK_PX && Math.abs(drag.dy) < GESTURE_LOCK_PX) {
      this._setExpanded(!this.isExpanded)
      return
    }

    if (drag.axis === "y" && drag.canDragVertical) {
      this._finishVerticalDrag(drag.dy, drag.dy / elapsed)
    } else if (drag.axis === "x" && this.citationIds.length > 1) {
      this._finishHorizontalDrag(drag.dx, drag.startIdx, drag.width, Math.abs(drag.dx) / elapsed)
    }
  }

  _finishVerticalDrag(dy, velocity) {
    this.backdropTarget.style.transition = ""
    this.popoverTarget.style.transition = ""

    if (this.isExpanded) {
      if (dy > FAST_CLOSE_FROM_EXPANDED_PX || (dy > CLOSE_DRAG_PX && velocity > FLICK_FAST_CLOSE_VELOCITY)) {
        this._applyMobileScrollHeights(this._normalScrollHeight(), false)
        this.close()
      } else if (dy >= EXPAND_DRAG_PX || (dy > SWIPE_FLICK_PX && velocity > FLICK_EXPAND_VELOCITY)) {
        this._snapSheetOpen(false)
      } else {
        this._snapSheetOpen(true)
      }
      return
    }

    if (dy <= -EXPAND_DRAG_PX || (dy < -SWIPE_FLICK_PX && velocity < -FLICK_EXPAND_VELOCITY)) {
      this._snapSheetOpen(true)
    } else if (dy >= CLOSE_DRAG_PX || (dy > SWIPE_FLICK_PX && velocity > FLICK_CLOSE_VELOCITY)) {
      this.close()
    } else {
      this._snapSheetOpen(false)
    }
  }

  _snapSheetOpen(expanded) {
    this.popoverTarget.style.transform = "translateY(0)"
    this.backdropTarget.style.opacity = "1"
    this._setExpanded(expanded)
  }

  _finishHorizontalDrag(dx, startIdx, width, velocity) {
    const threshold = width * SWIPE_RATIO
    const goNext = (dx <= -threshold || (dx < -SWIPE_FLICK_PX && velocity > SWIPE_FLICK_VELOCITY)) && startIdx + 1 < this.citationIds.length
    const goPrev = (dx >= threshold || (dx > SWIPE_FLICK_PX && velocity > SWIPE_FLICK_VELOCITY)) && startIdx - 1 >= 0

    if (goNext) {
      this._activateSlide(startIdx + 1, true)
    } else if (goPrev) {
      this._activateSlide(startIdx - 1, true)
    } else {
      this._activateSlide(startIdx, true)
    }
  }

  _resetSheetStyles() {
    this.popoverTarget.style.transition = ""
    this.popoverTarget.style.transform = ""
  }

  _handleDocumentClick(event) {
    if (!this.isOpen) return
    if (this.popoverTarget.contains(event.target)) return
    if (event.target.closest("[data-citation-id]")) return

    this.close()
  }

  _handleKeydown(event) {
    if (event.key === "Escape" && this.isOpen) this.close()
  }

  _updateHighlights() {
    this.element.querySelectorAll("[data-citation-id]").forEach((el) => {
      if (this.popoverTarget.contains(el)) return

      el.classList.toggle(ACTIVE_CLASS, el.dataset.citationId === this.activeCitationId)
    })
  }
}
