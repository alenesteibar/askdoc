# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentTextExtractor do
  subject(:extractor) { described_class.new(document) }

  let(:document) { create(:document) }

  describe "#call" do
    context "when no file is attached" do
      it "returns an empty string" do
        expect(extractor.call).to eq("")
      end
    end

    context "when the file is plain text" do
      before do
        document.file.attach(
          io: StringIO.new("plain text content"),
          filename: "doc.txt",
          content_type: "text/plain"
        )
      end

      it "returns the file content directly" do
        expect(extractor.call).to eq("plain text content")
      end
    end

    context "when the file is markdown" do
      before do
        document.file.attach(
          io: StringIO.new("# Heading\n\nSome text"),
          filename: "doc.md",
          content_type: "text/markdown"
        )
      end

      it "returns the file content directly" do
        expect(extractor.call).to eq("# Heading\n\nSome text")
      end
    end

    context "when the file is a PDF" do
      let(:pdf_path) { Rails.root.join("spec/fixtures/files/sample.pdf") }
      let(:expected_text) { "Hello PDF" }

      before do
        document.file.attach(
          io: StringIO.new(File.binread(pdf_path)),
          filename: "sample.pdf",
          content_type: "application/pdf"
        )
      end

      it "extracts text from the PDF" do
        expect(extractor.call).to include(expected_text)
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
