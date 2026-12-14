# frozen_string_literal: true

require "rails_helper"

RSpec.describe PdfPageCounter do
  subject(:counter) { described_class.new(io) }

  let(:io) { StringIO.new(content) }
  let(:content) { file_fixture("pages_101.pdf").binread }

  describe "#call" do
    context "when the PDF is readable" do
      let(:expected_pages) { 101 }

      it "returns the page count" do
        expect(counter.call).to eq(expected_pages)
      end

      it "leaves the IO at the start" do
        counter.call
        expect(io.pos).to eq(0)
      end
    end

    context "when the IO was already read" do
      let(:expected_pages) { 101 }

      before { io.read }

      it "still counts every page" do
        expect(counter.call).to eq(expected_pages)
      end
    end

    context "when the PDF has one page" do
      let(:content) { file_fixture("sample.pdf").binread }
      let(:expected_pages) { 1 }

      it "returns the page count" do
        expect(counter.call).to eq(expected_pages)
      end
    end

    context "when the content is not a valid PDF" do
      let(:content) { "hello" }

      it "returns nil" do
        expect(counter.call).to be_nil
      end
    end
  end
end
