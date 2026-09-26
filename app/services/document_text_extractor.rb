# frozen_string_literal: true

class DocumentTextExtractor
  PDF_CONTENT_TYPE = "application/pdf"

  def initialize(document)
    @document = document
  end

  def call
    return "" unless @document.file.attached?

    if @document.file.blob.content_type == PDF_CONTENT_TYPE
      extract_pdf_text
    else
      @document.file.download
    end
  end

  private

  def extract_pdf_text
    PDF::Reader.new(StringIO.new(@document.file.download)).pages.map(&:text).join("\n")
  rescue PDF::Reader::MalformedPDFError
    ""
  end
end
