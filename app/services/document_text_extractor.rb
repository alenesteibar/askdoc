# frozen_string_literal: true

class DocumentTextExtractor
  def initialize(document)
    @document = document
  end

  def call
    return "" unless @document.file.attached?

    extract_pdf_text
  end

  private

  def extract_pdf_text
    PDF::Reader.new(StringIO.new(@document.file.download)).pages.map(&:text).join("\n")
  rescue PDF::Reader::MalformedPDFError
    ""
  end
end
