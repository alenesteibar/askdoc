# frozen_string_literal: true

# Extracts raw plain text from a PDF using PDF::Reader (used as a fallback when LLM extraction fails).
class PdfPlainTextExtractor
  READ_ERRORS = PdfPageCounter::READ_ERRORS
  PAGE_SEPARATOR = "\n"

  def initialize(document)
    @document = document
  end

  def call
    return "" unless @document.file.attached?

    extract_text(@document.file.download)
  end

  private

  def extract_text(pdf_bytes)
    PDF::Reader.new(StringIO.new(pdf_bytes)).pages.map(&:text).join(PAGE_SEPARATOR)
  rescue *READ_ERRORS
    ""
  end
end
