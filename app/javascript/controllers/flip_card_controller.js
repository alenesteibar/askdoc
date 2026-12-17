import { Controller } from "@hotwired/stimulus"

// Cards flip on hover with CSS; touch screens without hover flip them on tap instead.
export default class extends Controller {
  toggle() {
    if (matchMedia("(hover: none)").matches) this.element.classList.toggle("flipped")
  }
}
