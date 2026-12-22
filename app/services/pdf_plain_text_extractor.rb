# frozen_string_literal: true

# Extracts raw plain text from a PDF using PDF::Reader (used as a fallback when LLM extraction fails).
class PdfPlainTextExtractor
  READ_ERRORS = PdfPageCounter::READ_ERRORS
  PAGE_SEPARATOR = "\n\n"

  def initialize(document)
    @document = document
  end

  def call
    return "" unless @document.file.attached?

    extract_text(@document.file.download)
  end

  private

  def extract_text(pdf_bytes)
    PDF::Reader.new(StringIO.new(pdf_bytes)).pages
      .each_with_index
      .filter_map { |page, index| format_page(page.text, index + 1) }
      .join(PAGE_SEPARATOR)
  rescue *READ_ERRORS
    ""
  end

  def format_page(text, page_number)
    return if text.blank?

    "#{TextChunker.page_marker(page_number)}\n#{text}"
  end
end
