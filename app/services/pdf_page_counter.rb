# frozen_string_literal: true

# Counts the pages of a PDF read from an IO. Returns nil when the PDF cannot be read.
class PdfPageCounter
  READ_ERRORS = [
    PDF::Reader::MalformedPDFError,
    PDF::Reader::UnsupportedFeatureError,
    PDF::Reader::EncryptedPDFError
  ].freeze

  def initialize(io)
    @io = io
  end

  def call
    PDF::Reader.new(StringIO.new(read_from_start)).page_count
  rescue *READ_ERRORS
    nil
  end

  private

  # Leaves the IO at the start so ActiveStorage can still upload it afterwards.
  def read_from_start
    @io.rewind
    content = @io.read
    @io.rewind
    content
  end
end
