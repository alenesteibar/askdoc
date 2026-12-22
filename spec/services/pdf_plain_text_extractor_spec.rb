# frozen_string_literal: true

require "rails_helper"

RSpec.describe PdfPlainTextExtractor do
  subject(:extractor) { described_class.new(document) }

  let(:document) { create(:document) }

  describe "#call" do
    context "when no file is attached" do
      let(:document) { build(:document, :without_file) }

      it "returns an empty string" do
        expect(extractor.call).to eq("")
      end
    end

    context "when the file is a valid PDF" do
      let(:pdf_path) { Rails.root.join("spec/fixtures/files/sample.pdf") }
      let(:expected_text) { "Hello PDF" }

      before do
        document.file.attach(
          io: StringIO.new(File.binread(pdf_path)),
          filename: "sample.pdf",
          content_type: "application/pdf"
        )
      end

      it "extracts plain text prefixed with page markers" do
        expect(extractor.call).to include("<!-- page:1 -->", expected_text)
      end
    end

    context "when the PDF is malformed" do
      before do
        document.file.attach(
          io: StringIO.new("not a pdf"),
          filename: "broken.pdf",
          content_type: "application/pdf"
        )
      end

      it "returns an empty string" do
        expect(extractor.call).to eq("")
      end
    end
  end
end
