import { Controller } from "@hotwired/stimulus"

const BYTES_PER_KB = 1024
const BYTES_PER_MB = BYTES_PER_KB * 1024
const PDF_CONTENT_TYPE = "application/pdf"
const PDF_EXTENSION = ".pdf"
const ACTIVE_CLASS = "dropzone-active"

export default class extends Controller {
  static values = {
    requireFile: { type: Boolean, default: true }
  }

  static targets = [
    "input",
    "titleInput",
    "titleErrorIcon",
    "titleErrorText",
    "emptyZone",
    "selectedZone",
    "errorZone",
    "fileName",
    "fileSize",
    "errorTitle",
    "errorSubtitle",
    "sheet",
    "check",
    "meta"
  ]

  connect() {
    this.dragCounter = 0
  }

  validateSubmit(event) {
    const missingFile = this.requireFileValue && !this.hasSelectedFile()
    // A locked title means no file yet: the file error says what to do first.
    const missingTitle = this.hasTitleInputTarget && !this.titleInputTarget.disabled && this.titleInputTarget.value.trim() === ""

    if (!missingFile && !missingTitle) return

    event.preventDefault()

    if (missingFile) {
      this.showFileError("File can't be blank", "Please choose a PDF file to upload.")
    }

    if (missingTitle) {
      this.showTitleError("Title can't be blank")
      if (!missingFile) this.titleInputTarget.focus()
    }
  }

  clearTitleError() {
    if (!this.hasTitleInputTarget) return

    this.titleInputTarget.classList.remove("border-rose-300", "focus:ring-rose-200")
    this.titleInputTarget.classList.add("border-brand-line", "focus:border-brand-blue", "focus:ring-brand-blue/20")
    this.titleInputTarget.setAttribute("aria-invalid", "false")
    if (this.hasTitleErrorIconTarget) this.titleErrorIconTarget.classList.add("hidden")
    if (this.hasTitleErrorTextTarget) this.titleErrorTextTarget.classList.add("hidden")
  }

  openPicker() {
    this.inputTarget.click()
  }

  keydown(event) {
    if (event.key !== "Enter" && event.key !== " ") return

    event.preventDefault()
    this.openPicker()
  }

  fileChanged() {
    const file = this.inputTarget.files[0]
    if (file) this.applyFile(file)
  }

  dragEnter(event) {
    event.preventDefault()
    this.dragCounter += 1
    this.setDragHighlight(true)
  }

  dragOver(event) {
    event.preventDefault()
  }

  dragLeave() {
    this.dragCounter -= 1
    if (this.dragCounter > 0) return

    this.dragCounter = 0
    this.setDragHighlight(false)
  }

  drop(event) {
    event.preventDefault()
    this.dragCounter = 0
    this.setDragHighlight(false)

    const file = event.dataTransfer?.files?.[0]
    if (!file) return

    if (!this.isPdf(file)) {
      this.showInvalidFileError(file)
      return
    }

    this.assignFileToInput(file)
    this.showSelectedFile(file)
  }

  clearFile() {
    this.inputTarget.value = ""
    this.showZone("empty")
    this.dispatch("fileCleared")
  }

  hasSelectedFile() {
    return this.inputTarget.files && this.inputTarget.files.length > 0
  }

  applyFile(file) {
    if (!this.isPdf(file)) {
      this.showInvalidFileError(file)
      return
    }

    this.showSelectedFile(file)
  }

  assignFileToInput(file) {
    const transfer = new DataTransfer()
    transfer.items.add(file)
    this.inputTarget.files = transfer.files
  }

  showSelectedFile(file) {
    this.fileNameTarget.textContent = file.name
    this.fileNameTarget.title = file.name
    this.fileSizeTarget.textContent = this.formatBytes(file.size)
    this.showZone("selected")
    this.replayAnimations()
    this.dispatch("fileSelected", { detail: { file } })
  }

  showInvalidFileError(file) {
    this.inputTarget.value = ""
    this.showFileError("Unsupported file type", `"${file.name}" is not a PDF file.`)
    this.dispatch("fileCleared")
  }

  showFileError(title, subtitle) {
    this.errorTitleTarget.textContent = title
    this.errorSubtitleTarget.textContent = subtitle
    this.showZone("error")
  }

  showTitleError(message) {
    this.titleInputTarget.classList.remove("border-brand-line", "focus:border-brand-blue", "focus:ring-brand-blue/20")
    this.titleInputTarget.classList.add("border-rose-300", "focus:ring-rose-200")
    this.titleInputTarget.setAttribute("aria-invalid", "true")
    if (this.hasTitleErrorIconTarget) this.titleErrorIconTarget.classList.remove("hidden")
    if (this.hasTitleErrorTextTarget) {
      this.titleErrorTextTarget.textContent = message
      this.titleErrorTextTarget.classList.remove("hidden")
    }
  }

  showZone(zone) {
    this.emptyZoneTarget.classList.toggle("hidden", zone !== "empty")
    this.selectedZoneTarget.classList.toggle("hidden", zone !== "selected")
    this.errorZoneTarget.classList.toggle("hidden", zone !== "error")
  }

  setDragHighlight(active) {
    this.emptyZoneTarget.classList.toggle(ACTIVE_CLASS, active)
    this.errorZoneTarget.classList.toggle(ACTIVE_CLASS, active)
  }

  replayAnimations() {
    this.restartAnimation(this.sheetTarget, "animate-sheet-in")
    this.restartAnimation(this.checkTarget, "animate-check-pop")
    this.restartAnimation(this.metaTarget, "animate-meta-in")
  }

  restartAnimation(element, className) {
    element.classList.remove(className)
    void element.offsetWidth
    element.classList.add(className)
  }

  isPdf(file) {
    return file.type === PDF_CONTENT_TYPE || file.name.toLowerCase().endsWith(PDF_EXTENSION)
  }

  formatBytes(bytes) {
    if (bytes < BYTES_PER_KB) return `${bytes} B`
    if (bytes < BYTES_PER_MB) return `${(bytes / BYTES_PER_KB).toFixed(1)} KB`
    return `${(bytes / BYTES_PER_MB).toFixed(1)} MB`
  }
}
