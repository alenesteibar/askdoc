# frozen_string_literal: true

# Splits a multi-page PDF into smaller PDF binaries so each batch stays within LLM output limits.
class PdfPageSplitter
  DEFAULT_BATCH_SIZE = 15

  def initialize(batch_size: DEFAULT_BATCH_SIZE)
    @batch_size = batch_size
  end

  def call(pdf_bytes)
    parsed = CombinePDF.parse(pdf_bytes)
    return [ pdf_bytes ] if parsed.pages.size <= @batch_size

    parsed.pages.each_slice(@batch_size).map { |pages| build_pdf(pages) }
  rescue StandardError
    [ pdf_bytes ]
  end

  private

  def build_pdf(pages)
    batch = CombinePDF.new
    pages.each { |page| batch << page }
    batch.to_pdf
  end
end
