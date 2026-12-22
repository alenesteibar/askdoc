# frozen_string_literal: true

# Splits a multi-page PDF into smaller PDF binaries so each batch stays within LLM output limits.
class PdfPageSplitter
  DEFAULT_BATCH_SIZE = 15

  Batch = Data.define(:pdf_bytes, :start_page)

  def initialize(batch_size: DEFAULT_BATCH_SIZE)
    @batch_size = batch_size
  end

  def call(pdf_bytes)
    parsed = CombinePDF.parse(pdf_bytes)
    return [ single_batch(pdf_bytes) ] if parsed.pages.size <= @batch_size

    parsed.pages.each_slice(@batch_size).with_index.map do |pages, index|
      Batch.new(pdf_bytes: build_pdf(pages), start_page: (index * @batch_size) + 1)
    end
  rescue StandardError
    [ single_batch(pdf_bytes) ]
  end

  private

  def single_batch(pdf_bytes)
    Batch.new(pdf_bytes: pdf_bytes, start_page: 1)
  end

  def build_pdf(pages)
    batch = CombinePDF.new
    pages.each { |page| batch << page }
    batch.to_pdf
  end
end
