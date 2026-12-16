# frozen_string_literal: true

require "rails_helper"

RSpec.describe PdfPageSplitter do
  subject(:batches) { described_class.new(batch_size: batch_size).call(pdf_bytes) }

  let(:batch_size) { 2 }
  let(:sample_pdf) { File.binread(Rails.root.join("spec/fixtures/files/sample.pdf")) }
  let(:pdf_bytes) { sample_pdf }

  def build_multipage_pdf(page_count)
    combined = CombinePDF.new
    page_count.times { combined << CombinePDF.parse(sample_pdf) }
    combined.to_pdf
  end

  describe "#call" do
    context "when page count is within batch size" do
      let(:pdf_bytes) { build_multipage_pdf(2) }

      it "returns the original PDF in a single batch" do
        expect(batches).to eq([ pdf_bytes ])
      end
    end

    context "when page count exceeds batch size" do
      let(:pdf_bytes) { build_multipage_pdf(5) }
      let(:expected_page_counts) { [ 2, 2, 1 ] }

      it "splits the PDF into batches of at most batch_size pages" do
        page_counts = batches.map { |bytes| PDF::Reader.new(StringIO.new(bytes)).page_count }
        expect(page_counts).to eq(expected_page_counts)
      end
    end

    context "when the input cannot be parsed" do
      let(:pdf_bytes) { "not a valid pdf" }

      it "returns the original bytes as a single batch" do
        expect(batches).to eq([ pdf_bytes ])
      end
    end
  end
end
