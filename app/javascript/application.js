// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

Turbo.config.forms.confirm = (message) => {
  const dialog = document.getElementById("turbo-confirm")
  if (!dialog) return Promise.resolve(window.confirm(message))

  dialog.querySelector("[data-confirm-title]").textContent = message
  dialog.returnValue = "cancel"
  dialog.showModal()

  return new Promise((resolve) => {
    const onClose = () => {
      dialog.removeEventListener("click", onBackdropClick)
      resolve(dialog.returnValue === "confirm")
    }
    const onBackdropClick = (event) => {
      if (event.target === dialog) dialog.close("cancel")
    }

    dialog.addEventListener("close", onClose, { once: true })
    dialog.addEventListener("click", onBackdropClick)
  })
}
